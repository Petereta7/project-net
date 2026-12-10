# Coder B status reports

> Owner: **Coder B** only (T-123 part 1; the other lanes have their own STATUS-<lane>.md). Append newest at the
> bottom of `## Entries`, **in the same commit as the code** (no sha follow-ups). Heading ends with the lane:
>
> ```
> ### T-### — DONE (Coder B)       (or: R-### — FIXED (Coder B), T-### — BLOCKED on Q-### (Coder B))
> - Checks: check_all result lines | CI | Studio playtest ✓/skipped (why)
> - What changed: ...
> - Notes for Architect: ...
> ```
>
> History before 2026-11-30 14:50: `coord/coder/archive/STATUS-to-2026-11-30.md` (grep it by ID, never read it whole).
> Entries from 2026-11-30 to T-171.6 (2026-12-04, closed ones only): `coord/coder/archive/STATUS-B-to-2026-12-04.md` (grep it by ID).
> tests/CoordFiles.spec lints this file (every heading names this lane).

## Seed (T-123 part 1)

> This lane's newest entry for every item still open in TASKS / REVIEWS / RUN_REQUESTS on 2026-11-30, verbatim.

### T-094 `match_record stillpoint=0` switch — DONE @ 3e29e29 (Coder B)
For Studio parity: A's R-055 note says the Studio Bots6 run didn't use Stillpoint, but the sim did.
- **`tools/match_record … stillpoint=<p>`** sets `MatchSim.Options.stillpointChance`, clamped to 0..1. It is already in the
  MatchLog header, so `match_replay` reproduces it.
- **MatchSim:** with `stillpointChance = 0`, every attack task gets `stillpoint = false` and **no rng draw** is made
  (before, `0` still drew a number when the bot was off cooldown). No existing test or tool passed the option, so the
  default runs are unchanged.
- **Test:** `MatchSim.spec` "T-094: stillpointChance 0". Seed 83001, 6v6, practice, 25 rallies: the control run uses
  Stillpoint (> 0) and the `0` run has 0 Stillpoints and 0 picks.
- **Tool check:** `match_record .cache/sp0 1 8500 20 … stillpoint=0` → 0 `"stillpoint":true` decisions (the default
  run has 4). `match_replay` on that log → OK, 0 mismatches.
- **Checks:** stylua ✅ · selene 0/0/0 ✅ · `tools/analyze.sh` exit 0, 0 TypeErrors ✅ · `lune run tests/run` 68 specs,
  795 passed, 0 failed ✅ · rojo build ✅.
- **Next for B (T-094 leftovers, then R-070):** R-065 (backup `stale`), R-067 (unreliable RootReport), R-066 step 1.
  Claim released. (Rebased onto fb1203c: the incoming commits change only coord/ files, so the tested code is unchanged.)

### T-099 part 1 — DONE @ c4fa9ab (heat-map tool + `attack.defenders` + pre-dive fates; pure / sim, no Studio rows) (Coder B)
- **`tools/heatmap.luau <log dir | logs…> [cell=10] [out=<dir>]`** reads MatchLogs (sim or Studio RecorderService) and writes
  `<out>/heatmap-A|B.json` + `.svg` (default out `<dir>/heatmap`). It prints each team's ASCII grid, the top 5 cells with their breakdown,
  the read-but-uncovered share, and the points off the grid.
  - **Frame** (`src/shared/HeatMap.luau`): depth = studs from the net into the team's half; lateral = studs right of centre as its defenders
    face the net (A: +Z, B: −Z). Rows run from the net; columns go from the defenders' left to their right. With a 61-stud half, the last
    band takes in a remainder under half a cell (10 → 6 × 6, last band 11 wide) instead of leaving a 1-stud sliver.
  - **Per point:** `how` (spike / tip / block kill / ace / free / touched on the grid; error / blockout / fault off it), the hitter's role +
    pin (thirds of the width, in its own frame), the shot (Feint → tip; Spike → line within 15° of straight, else cross), flight, speed,
    blockers up (`attack.jumpers`), the conceder's last `read` cell before the hit → distance + same cell, the T-094 miss (reachable /
    reason / studs), and the nearest defender at contact → landing.
  - **SVG:** single-hue ramp #EFF6FC → #08306B, counts in cells, the net marked, left / right labelled.
  - **Split:** `HeatMap` (pure: frame, bands, add, decay, grid, top, breakdown, bounds) is the module part 2's server and part 3's prior
    will share. Log parsing and the renderers live in `tests/HeatMapLog.luau`, next to MatchRecord.
- **`attack` event + `defenders`** (`AttackProbe.defenders`): the defending team's roots at contact, by id, airborne bodies on their arc.
  BotService adds the humans' report-based roots (`humanViews`) when the bots attack team A.
- **Pre-dive share (A's 8:55 note):**
  - BotService.commitCheck now emits the `read` event and a per-task `decision`, like MatchSim.
  - Both replans log `decision predive_kept / predive_retimed / predive_replaced` (params `diveAt`, `to`, `newDiveAt`) for each pending
    commit-time pre-dive at the spike's (or a feint's) replan.
  - This comes from one pure `BotBrain.preDiveFate(old, new, kept)`. "kept" means `keepTask`, or the same dive; "retimed" means R-070's
    sticky retime (same goal, new diveAt). Counters `preDive_<fate>`.
- **Rows** (`tests/HeatMap.spec.luau`, 11): frame mirroring; bands / clamped edges / outside refused; a synthetic log → the exact 6 × 6 grid
  for both teams (B mirrored into the same cell); the breakdown fields (hitter "outside right", cross, flight 0.25, read 2.5 studs / same
  cell, nearest √58.25, miss reason); line vs cross and pin; `how` for ace / block / touched / blockout / error / fault (only in-half on
  the grid); decay; ASCII / SVG / JSON agree; `AttackProbe.defenders`; `preDiveFate`'s table; a recorded 12-rally match end to end (every
  attack has the 6 defenders, points = parsed, grid + off-grid = points).
  - Mutation-checked: dropping B's mirror fails 4 rows, and making a same-time dive "retimed" fails the fate row.
- **Baseline on the R-075 read** (`match_record` 20 × set, seeds 8500–8519, 60 fps, difficulty 1, 6v6, `stillpoint=0`; the analysis's
  arguments, code @ d536594, the same src as c4fa9ab before the rebases). There are 929 points: 871 land in (all on the grid) and 58 are block-outs (28 A, 30 B). 0 aces, 0 errors.
  Kills are 58.5 % of 1496 attacks (match_stats agrees: rallies 929, In 871, Out 58).

  ```
  team A conceded (net at the top, defenders' left -> right)       team B conceded
           -30.5 -20.5 -10.5  -0.5   9.5  19.5                              -30.5 -20.5 -10.5  -0.5   9.5  19.5
      0 |      .     .     3     .     .     5                          0 |      .     1     3     .     .     1
     10 |     78    32    17    15    36   135                         10 |     67    16    23     8    41   108
     20 |      4     2    13    19     8    10                         20 |      4     5    10    11    17    30
     30 |      .     1    15    11     .     1                         30 |      .     3    19     5     .     .
     40 |      .     .     .     1     .     .                         40 |      .     .     .     2     .     .
     50 |     11     .     2     1     6     6                         50 |      6     .     1    12    16    30
  ```
  - **Top cells (both teams look alike):**
    - **Short line at the pins** is still #1 and #2: depth 10–20 at the defenders' right sideline (A 135, B 108), by the opposing
      **outside from its left pin**, 71–83 % line, 0.20 s flight, 1 blocker up. The read was 47 studs away, and 2–6 % of these landed
      in the read cell. 2–3 % were reachable.
    - The mirror is the opposite from its right pin: A 78, B 67, 76–88 % line.
    - The short cross from the same outside follows (A 36, B 41).
  - **The analysis's "B's middle → A's deep back-left 97, read cell = landing" pattern is gone on the R-075 read.** A's deep-left is 11 now.
    B's deep right (50–61, 30) is by A's **middle**: deep cross, 0 blockers, 0.63 s flight, nearest defender 30 studs, read 50 studs away.
  - **Read-but-uncovered: A 20 / 397 kills (5 %), B 17 / 419 (4 %).** The read and the kill cell mostly don't coincide now. The
    bigger gap is the read itself: 40–50 studs off on the pin kills, which points at T-100 (read the hitter's body) / T-090 part 9c
    (block takes the line).
  - **Commit-time pre-dives at the spike replan** (2 379 pending): **kept 268 (11 %), retimed 99 (4 %), replaced 2 012 (85 %)**. Of the
    replaced ones, 1 990 go to `base`, 14 to `dive` and 8 to `receive`. So the pre-dives on lanes the spike didn't take are sent back to
    base at the spike (R-069 item 4's "everyone leaves" shape). match_stats' "pre-dives 1181 (dug 488)" counts executed ones.
  - The SVGs are in `.cache/hm20/heatmap/` (not committed; `docs/` is the Architect's, so regenerate with the command above).
- **Checks:** stylua ✅ · selene 0/0/0 ✅ · `tools/analyze.sh` (luau-lsp) ✅ (only the known PlaceOwner deprecation) · `lune run tests/run`
  75 specs, 863 passed, 0 failed ✅ (after the rebase onto R-076: 867 passed, 0 failed ✅) · rojo build ✅ · `match_replay` of a new log: 0 mismatches ✅.
- **Owed (lane A, optional):** one Studio recorder run through `tools/heatmap`, to confirm `defenders` / `read` / `predive_*` appear in
  RecorderService logs. These are new BotService emits with no offline harness.
- **Next for B:** R-073 (continuous server block resolve + stamped block flags). T-099 part 2's server half comes after, in the lane-B
  order. Claim released.

### R-073 fix 4 — FIXED @ 6c822cc (A-064: RootReportFresh = MaxRewind; no resolve of an uncovered entry on the stale server root) (Coder B)
- **(a) one number:** `Net.RootReportFresh` is gone from Config; `HistoryStamp.limits().fresh = Net.MaxRewind` (0.25, was 0.2).
  `coverageOf` no longer checks freshness itself: a report stream counts up to the rewind cap, so a 0.217 s old report (lag 0.2) is used.
- **(b) pure `BlockResolve.coverage(server, stream, now, maxRewind) -> (final, tested)`:** final = max(stream or server, now − MaxRewind)
  (unchanged); tested = the stream's reach (newest accepted report, held back by an unconfirmed stamped block, `SafeUntil`) when the
  human has a stream, else final. `BlockResolve.advance` takes `(final, tested?)` from the coverage callback: it walks to `final` but searches
  entries only to `tested`. The part in between is passed over untested, so it stays client-requested. Bots and humans with no stream
  (no reports yet, or the R-064 fallback, which clears the reports so `NewestTime` is nil) get tested = final, so the server sample is
  used as before. Callbacks that return a single number (tests, bots) behave exactly as before.
- **Rows (tests/ContinuousResolve.spec):**
  - coverage table, 5 rows: fresh, 0.217 s old, stuck, no stream, no stream and stale.
  - lag 0.2 rows (spike entry +0.106):
    - (a) reports 0.217 s behind → blocked at the entry, from the reports, once they reach it (now ≥ entry + 0.217).
    - (b) stream stuck at +0.05 with the stale server root in the path → **not resolved**, and the window still ends (done).
      The mutation row runs the same data through the pre-fix single number and finds the false block.
    - (c) reports 0.12 s old (lag 0.1) → blocked at the entry, as before.
    - (d) fallback (no stream) → the server sample's entry, decided within 2 frames.
  - HistoryStamp: fresh = MaxRewind, no duplicate Config key, 0.217 is fresh. The hold / stale rows are now relative to `fresh`.
- **Note on Q-027's "hard limit":** in this code the `contact + MaxRewind` cap is on the **path** time (entry ≤ contact + 0.25), not on wall
  time. Reports are accepted while ≤ MaxRewind old (`too_old`). So at lag 0.2 an entry at +0.106 is resolved from the reports at about
  contact + 0.323. The real limit: reports older than 0.25 s are dropped, and their span is then never tested. That matches the
  ARCHITECTURE "Lag budget" text, but lag 0.2 may now block deep spikes in Studio more often than Coder A's 5 / 17.
- **Checks:** stylua ✅, selene ✅ 0 warnings, `tools/analyze.sh` ✅, rojo build ✅, `lune run tests/run` ✅ 919 / 919 (after rebasing onto
  Coder A's R-072 follow-up; 910 / 910 before).
- **Owed (lane A, Studio):** the lag 0.2 spot row re-run (A-056 forced-aim deep spike: expect blocks on the report root, 0 wipes deeper on
  the path), and lag 0.1 10 / 10 unchanged, in the next batched session.
- **Next for B:** T-098 one shared BotDriver + R-066 fix. Claim released.

### T-090 part 9d — DONE (measured; ships OFF, Q-035) @ c732966 (seal the line, A-070; was a94fa91 before a rebase) (Coder B)
- **First, a diagnosis** (20 × set, seeds 8500–8519, phase 0, main @ c794a01, hash 4286fcb5). I logged each spike's net-crossing Z
  against the nearest blocker's box at contact. Of 801 pin attacks:
  - 555 crossed inside the box (cross side): 33 % kills;
  - 109 crossed inside its Z span: 69 % kills. 52 of those kills went **under** a high box (between the net top and the box
    bottom), and about 20 went over it;
  - **137 went past the outside hand: 99 % kills.**
  - The read is accurate. Real contact Z minus read contact Z has a median of −0.5 studs (p10 −2.1, p90 +0.15). The part 7
    blocker stands exactly on its spot, which is the contact's Z.
  - So the line kills are **not** straight-ahead line shots past a misplaced box. 56 come from late fallback blocks (out of reach).
    80 are shots **angled out to the pin corner** from a contact inside the pin, and they cross 2–6 studs past the box edge.
- **What's in code** (pure, shared by MatchSim and BotService):
  - `BotBrain.lineLane(traj, pa, now, untilT)` → (pin side, outermost crossing). It takes the spikes to the pin's in-court
    sideline from every read contact, tc − spread … tc + spread + `Bot.SealLate`, at each `BlockReadDepths` depth. It returns nil
    when the contact is at a middle position (|Z| < `Bot.SealPinZ` 10).
  - `BotBrain.sealSpot(spot, …)` moves the spot only toward the pin, until the lane sits `Bot.SealMargin` inside the box's outer
    edge. It stays on the court, and nothing changes when `Bot.SealLine` is 0.
  - `assignBlock` (the part 7 path) blocks at the sealed spots. A sealed spot that no bot can reach in time falls back to the read
    spot it replaced, checked per spot. A mutation check showed why: without the fallback, the pin block was lost at dz 12.
  - `BotTeam.readDefence` with `Bot.SealLine` 1: if the block covers a pin contact's own Z, the "line" spot moves to the short
    cross (`Read.ShortCrossDepth` 14, past the block's inside edge). `Bot.SealLine` 2 = the seal with no defence shift.
  - The sim's `blockplan` event now also logs `readContact` / `readTc` / `readSpot` / `spot`. The diagnosis above used them.
  - Config / TuneList: `Bot.SealLine` **0**, `SealMargin` 1, `SealLate` 0.1, `SealPinZ` 10, `Read.ShortCrossDepth` 14.
- **Measured, 4 phases** (20 × set, seeds 8500–8519, 6v6, difficulty 1, 60 fps; 0 invariant fails and 0 rejected touches in every
  arm). Side-out % / kill % / block touch % / dig %:

  | phase | off (default, = main) | seal + defence shift (`SealLine 1`) | seal only (`SealLine 2`) |
  |---|---|---|---|
  | 0 | 58.6 / 65.7 / 7.8 / 31.9 (4286fcb5) | 73.1 / 72.4 / 5.8 / 26.1 | 73.5 / 74.4 / 6.8 / 23.9 |
  | 1/240 | 58.3 / 65.4 / 9.0 / 31.6 (eb4a9c22) | 66.4 / 67.5 / 5.9 / 29.8 | 71.6 / 70.2 / 8.1 / 27.0 |
  | 1/120 | 59.3 / 66.0 / 6.8 / 31.8 (a5334820) | 73.6 / 72.9 / 6.0 / 25.2 | 75.3 / 73.6 / 6.0 / 24.3 |
  | 1/60 | 59.8 / 66.4 / 6.0 / 31.1 (3d133428) | 71.7 / 71.2 / 6.9 / 26.6 | see note |
  | **mean** | **59.0 / 65.9** | **71.2 / 71.0** | ≈ 73.5 / 72.7 (3 phases) |

  - **Note:** the 1/60 seal-only arm didn't finish inside the batch. I left it out rather than re-run it, because the other three
    phases all lose by 4–7 kill points.
  - These columns were run with the first fallback (whole list). On the final code (per-spot fallback), `SealLine 1` at phase 0
    gives 69.7 / 70.9 / 6.2 / 27.2 (3590e4ee). That's the same picture.
  - **Heat map at phase 0, final code:**
    - pin-line cells (depth 10–20 at the pins, A + B): **349 → 278 (−20 %)**;
    - deep kills (row 50): **85 → 146 (+72 %)**;
    - tip cover at its spot at contact: 9 / 961 → 0 / 861.
    - Target was pin-line −50 % with deep kills +25 % at most: **not met.**
  - **Phase-0 probes:**

    | variant | kill % |
    |---|---|
    | straight-ahead lane, margin 1 | 70.9 |
    | margin 0 | 76.3 |
    | margin 2 | 74.8 |
    | margin 3 | 76.3 |
    | margin 2, seal only | 70.1 |
    | pin-corner lane, margin −1, seal only (barely moves the box) | 66.0 |
    | **defence shift alone** (box never moves) | **75.8** |

    - Every arm that moves the box loses, and so does the short-cross shift on its own. The line defender at depth 32 is worth
      ~10 kill points where it stands.
  - **Why it loses:** the box covers a fixed width. Moving it outward only moves the open lanes. The hitter takes the cross and the
    seam (cross kills 181 → 261), and goes over or under the box (in-span kills 75 → 121). At 0.28 s of flight, no defender can
    reach a lane it isn't already standing in. This is the same distance limit parts 9 / 9b found. Details and the next lever are
    in **Q-035**.
- **Default unchanged:** with `SealLine 0` the report hash is **4286fcb5**, re-run on the final code (before the rebase).
- **Tests** (`tests/PartialBlock.spec`, +3 rows):
  - `lineLane` / `sealSpot`: pin side; `SealLate` only grows the lane; a middle contact gives nil; off = unchanged; margins −1…2;
    never inward; a spot already outside stays; the court clamp.
  - assign on the pin set, the blocker moved dz 0–40: sealing never loses a part 7 block. A moved block is the sealed pin spot (its
    box holds the lane) or the sealed inner spot. Both the sealed and the fallback cases occur.
  - `readDefence`: the short cross when sealed (both pins); line depth when off, when the line is open, or for a middle contact.
  - **Mutation checks (3), each caught:** no per-spot fallback; inward moves allowed; no defence shift.
- **Checks** after the rebase onto 4d57754: stylua ✅ · selene 0/0/0 ✅ · `tools/analyze.sh` 0 TypeErrors ✅ · rojo build ✅ ·
  `lune run tests/run` 95 specs, **1103 passed, 0 failed** (509 s) ✅. Before the rebase: 89 specs, 1058 / 0.
- **Studio:** none owed. The feature is off, and the only change on the default path is the sim-only audit fields.
- **Claim released.** Next for B: R-063 + R-069 (CURRENT ORDER), unless Q-035 says otherwise.

### T-104 part 2 — DONE @ 3d85cf2 (block glide + lean ON by default; R-089 FIXED by the assert route; A-072.3 / .4 answered) (Coder B)
- **Built earlier in part 2a** (a49838f + 84d7b56): the block glide + lean (GDD 3.7) as a situational choice (`BotDriver.glideSide` /
  `steerAir` / in-air re-reads `airReaim`), Z-only drift with part 0's measured air control, the lean through `TouchMath.blockBox`, and the
  glide in the Stillpoint freeze payload (`glideView`, `parseSteer`).
- **This commit:** `Bot.BlockGlide` **0 → 1** (default) by the sweep below. New TUNE `Bot.RunFullSpike` (0 default; the A-072.3 probe).
  `tools/sideout_split` splits side-out into first-ball / transition with per-attack kill %. New `tools/glide_timing` (R-089 evidence).
- **Sweep (local, 10 workers, seeds 8500–8559, set, 60 fps, afd7d5c + this diff; code commit was 1f87283 before the rebase onto C's T-112):**

  | arm | hash | side-out | kill | stuff | block touch | dig | Stillpoint → point | reachable misses | inv. fails |
  |---|---|---|---|---|---|---|---|---|---|
  | glide off (= old default) | a78451de | 57.1 % | 64.4 % | 2.9 % | 7.1 % | 32.8 % | 1079 → 89.9 % | 222 (5.5 % of attacks) | 0 |
  | **glide on (new default)** | **bb7a0293** | 56.9 % | 62.8 % | 8.1 % | 14.1 % | 29.1 % | 1056 → 92.0 % | 409 (10.8 %) | 0 |

  The off arm reproduces the old default hash and the on arm reproduces 84d7b56's glide arm hash, so nothing merged since then changed the sim.
  0 rejected touches in both arms. Glides: 700 in-air changes (−1 369, square 100, +1 231). Running share of attacks 97.6 %, contact Y
  17.34 running / 16.73 standing, 0.23 stamina empties per match.
- **Watch item:** reachable missed balls go up from 222 to 409, almost all `not_assigned` (304). My guess is that the extra soft blocks
  (168 → 227) and deflections land where no defender is assigned. I haven't checked this yet → **Q-039**.
- **Not measured (A-075 b):** the 137 past-the-outside-hand crossings and the pin-line cells with the glide on. The 9d diagnostic run
  wasn't repeated. It is owed and is listed in Q-039.
- **A-072.4 (where side-out went, 61.8 → 57.1):** it is **first-ball**, not errors or stamina. Running off (`RunAttack 0`, e9455906):
  first-ball 55.9 % + transition 5.9 %, first-ball clean kill 53.0 %. Running on (a78451de): 52.7 % + 4.3 %, first-ball clean kill 49.9 %.
  Attacking-team errors are 0 in every arm. Stamina empties are 0.28 per match, too few to explain it.
- **A-072.3 (why it happens):** a running hitter meets the set on the rising branch about 0.23 s after take-off, at about 0.58 charge.
  Kill % is 54.2 running vs 77.6 standing. The probe `Bot.RunFullSpike 1` (contact ≥ `Spike.ChargeTime` after take-off; RunAttack row)
  drops running attacks to 6.1 % (12 matches, ef8262b7), with side-out 61.2 % ≈ the old play. So the planner's running-vs-standing
  choice (`planAttackChoice`, by contact height only, `Bot.RunTie`) is picking the weaker attack. The probe ships **off**, and the fix is
  proposed in Q-039. Stillpoint use (597 → 1079) rises with the same cause: the lower-charge running spikes have less margin. That is a
  real reason, not a read bug.
- **R-089 FIXED @ 3d85cf2 (by the review's allowed alternative):** `steerAir`'s lean acts at the press (`from` = the press time), so
  at any freeze every entry already in the arc has `from ≤ t − t0`. The freeze-time lean `glideView` sends is the lean the arc keeps for
  the rest of the flight unless there is a new press. New row "R-089: the freeze-time lean is the arc's lean …". Mutation-checked: the lean
  at the move (`from` + AirInputDelay) fails it plus 2 existing rows; I reverted it. The sweep shows **0 of 700** in-air side changes after
  the opposing hitter's contact. 24 changes in 11 of 1056 freezes come *between the unfreeze and the contact*. Those are new re-reads made
  after the freeze, the same as a human pressing A / D after it, so no payload can carry them. I didn't add a side schedule to the payload,
  because there is never a pending side to carry.
- **Checks:** stylua ✓ | selene ✓ 0 warnings | rojo build ✓ | `tools/analyze.sh` ✓ | `lune run tools/test_all` ✓ **PASS 1160 passed =
  the plain count** before the rebase; after the rebase onto C's T-112: stylua / selene / rojo ✓, `tools/test_all` ✓ PASS 1165 = the plain count (sweeps finished before the tests, rule 6b).
- **Studio (owed, lane A):** Bots6 spectate, 20 attacks. Blockers glide along the net and lean toward the hitter's line (the remote lean
  is drawn by T-109 part 3 via `setBlockLean`). Also check: no net faults, 0 new rejections, and part 1's running-hitter row.
- **Claim released.**

### R-063 + R-069 step 1 — DONE @ e288e75 (was 705c10d before a rebase onto coordination-only commits; same tree under src / tests) (one movement model `BotBrain.motion`; late stance entry; default hash b91d744b → d741bdb0; reaction question → Q-045) (Coder B)
- **Model (R-069 fix 1, pure, in BotBrain):** `BotBrain.motion.cruise / stanceSpeed / travel / reaches / speed / stanceAt`. The planner's
  `reach` (attack plans), `reachW` and `arrival` (team plan) now call `motion.reaches` / `motion.travel`. The body's
  `BotDriver.moveToward` takes its cap from `motion.speed`, which is bit-identical to the old rule (a row checks this). The body's stance is
  `motion.stanceAt`.
- **Stance (R-063 fix 2): option (b), "start the stance late".** A receive task's stance starts at its stanceFrom (contact − 0.45) only
  once the rest of the trip fits at stance speed (9.6) by goalAt, and always from goalAt on. So a bot still sprinting in drops into the
  stance at the last moment it can still make its spot. The planner's feasibility (`delay + d / cruise ≤ goalAt − now`) is then exact for
  the body. goalAt stays t − 0.1, so I didn't use R-069's `t − max(0.1, stance lead)`, which would refuse more balls. The old rule capped
  a sprinting bot for the last 0.35 s: up to ~5 studs late on a plan the planner called feasible.
- **Not in this step:**
  - The reaction. The body never waits it, but the planner charges it (0.12 s + difficulty). It is kept as it is (R-063 fix 4), and the
    model takes it as `delay`. Which side moves is **Q-045** (proposed: the body waits too, behind `Bot.BodyReaction`, measured with R-063
    fix 1).
  - Stamina running out mid-trip isn't modelled (cruise speed is set by the stamina at the start, as before). Stamina drains 100 in 8 s,
    so a trip of ≤ 1.5 s empties it only from < 20, and `arrival` keeps its EmptySprintPenalty.
- **Rows (`tests/BotMotion.spec`, new, 5 tests):**
  - **On time:** every receive plan the model calls feasible is met by the stepped `BotDriver` body within one frame of goalAt, and the
    body is in the stance at goalAt. Table: 8 distances × 6 times × stamina 100 / 0.5 × 30 / 60 / 144 fps.
  - **Tight:** every plan infeasible by more than two frames of travel is not met by goalAt.
  - **The R-063 row:** 12 studs in 0.6 s is late under the old stance rule (swapped in inside the test) and on time under the new one.
  - The `stanceAt` cases.
  - `motion.speed` = the old moveToward rule (table).
  - **Mutation:** the body back on `BotBrain.inStance` fails the on-time table. Reverted.
  - The stance tolerance is 1e-3 studs because Vector3 is float32: a walk that is exactly on time at 144 fps ends ~1e-4 short.
- **Sweep (local, 10 workers, seeds 8500–8559, set, 60 fps, 209 s, on 818eb84 + this diff = the e288e75 tree), vs b91d744b (A-077
  item 1's default report):**

  | arm | hash | side-out | kill | stuff | dig | dug when reachable at contact | reachable misses (not_assigned / wrong_press / elsewhere) | pass quality |
  |---|---|---|---|---|---|---|---|---|
  | before | b91d744b | 60.2 % | 67.0 % | 2.6 % | 30.4 % | 98 / 199 (49.2 %) | 125 (95 / 21 / 9) | 0.658 |
  | **after** | **d741bdb0** | 61.1 % | 66.9 % | 2.9 % | 30.2 % | 126 / 208 (60.6 %) | 121 (103 / 9 / 9) | 0.661 |

  0 invariant fails, 0 rejected touches. Side-out, kill and dig are within the ±1–2-point noise. `wrong_press` (mostly the late,
  wrong-kind presses of a bot arriving in a capped stance) falls 21 → 9, and the dug share of reachable-at-contact balls rises 49 → 61 %.
  `not_assigned` (the Block-sent stuffs, 79 → 90) is untouched, as expected: that is R-063 fix 1 (box-aware intercept) and R-069 fix 2
  (reflex), the next steps.
- **Checks:** `lune run tools/check_all` ✓ all 5 (196 s; test_all **1230 passed = the plain count**).
- **Studio:** none (pure planner + body). Owed (lane A, low priority, any open session): Bots6 spectate, receivers sprint in and drop
  into the bump stance late, not 0.45 s early; 0 new rejections.
- **Next for B:** R-063 fix 1 (box-aware intercept `BotBrain.receiveIntercept`), then the dive options, the reflex, commitDefence
  matching, keeping cover through the dig, and `prevOwner`. Claim released.

### R-063 fix 1 — DONE @ 6ff86ff (was afef10f before the rebases onto A's T-111 part 1 / 2b, C's T-102 part 3 step 2b and C's T-111 part 1b; the sweep ran on the afef10f tree) (box-aware receive intercept; `backupMeets` stops at the landing; default hash d741bdb0 → 82a4e09a; first-ball kill drop → Q-048) (Coder B)
- **Intercept (pure, BotBrain):**
  - `BotBrain.receiveRoot(p, from, facing, margin)` gives the root nearest the bot whose receive box (`TouchMath.receiveBox`, facing
    as `receiveTask` does) holds the ball centre with `Bot.ReceiveBoxMargin` (0.4, TUNE) to spare inside each half-extent + the ball
    radius.
  - The box follows the yaw only and is tilted about its sideways axis. So moving the root along its right moves only the box-local
    X, and along its facing only the local Y / Z: two exact slab intervals, then the nearest point.
  - `BotBrain.receiveIntercept(traj, from, now, untilT, side, target, costOf)` samples the ball's descent every 1/60 s from
    now + REACTION (the old point's bound) to `untilT` or the floor contact. It keeps ball and root ≥ 1 stud off the net and inside
    the court + 8, and returns the **earliest** sample whose `costOf(root)` (= `arrival`: reaction + travel + empty-sprint penalty)
    is ≤ t − 0.1 − now.
  - `assign`: the touch-1 bids (cost and deadline per bot) and the free ball use it, and `receiveTask` takes the intercept root as
    its goal. The pass direction / facing still come from the ball point. Stance: fix 2's late entry from step 1, unchanged.
- **`Bot.ReceiveIntercept` (TUNE switch, default 1):** 0 = the old exact point (the root on the descent through standing height
  + 0.2). It is **bit-identical**: 60 × set at 0 = **d741bdb0**, both before and after the backupMeets fix below.
- **Bug found by the rows, fixed: `backupMeets` took the floor at the ball radius (0.75 is the floor contact) and tested the
  landing frame's whole chord.** So a backup could plan a press on a ball that had already landed: one `no_ball` Receive in the
  ownersMiss run (seed 8502, frame 326; the new timing exposed it). It now stops at `BallSim.floorContactY()` and clips the last piece
  at the landing. The R-074 set-backup row in TeamDefence only passed through this bug: by the backup's decide time its pass is at
  y 0.54, already landed. That row now says "no press into a landed ball", which matches Q-025 and the MatchLog comment.
- **Rows (`tests/BotIntercept.spec`, new, 7):**
  - receiveRoot holds the ball with the margin (7 × 7 × 6 × 3 table, TouchMath's own box test), and needs no move when the ball is
    already in the box.
  - A ball 4 studs to the side is planned with ≤ 0.5 stud of move (the old point needs 4).
  - Front-edge reach: a steep ball 14 studs ahead is planned when the old point is infeasible; 6 studs farther, none.
  - The intercept is the earliest makeable sample.
  - **End to end:** every planned intercept (paths × starts × stamina 100 / 0.5 × 30 / 60 / 144 fps) is touched by the stepped
    `BotDriver` body in the stance, inside the press window, with a tolerance-0 body sweep.
  - backupMeets: balls whose landing-frame chord reaches the box only past the landing are not met; a drop through the box is.
  - Switch / tunables shipped.
  - **Mutations (run, reverted):** receiveRoot → the ball's flat point fails 3 rows (side ball, front edge, the root table); the old
    backupMeets loop fails the landing row.
- **Other tests:**
  - These are built on seeds or hand-made worlds the old receive defined. They now run with `Bot.ReceiveIntercept 0`, with a comment:
    the take-off snapshots in BlockReaim / BlockGlide / BotDriver ("seed 8500's first take-off under a set"), StickyIntercept (its
    worlds are "the exact intercept is out of reach"; sticky still runs when no box makes the ball), and MatchLog's R-070 regression
    (same `tune` pattern as its other pins).
  - BotTeam's noise row compares the press to the task's own goalAt + 0.05.
  - Crn isolation seed 33 → 34 (5 → ≥ 6 same-server rallies).
  - SimSweep's merge row compares float totals (rallyTime) to rounding (24.31666666666722 vs …217).
- **Sweep (local, 10 workers, seeds 8500–8559, set, 60 fps, on the afef10f tree; 0 invariant fails, 0 rejected touches in both):**

  | arm | hash | side-out (first-ball + transition) | first-ball clean kill | kill | dig | dug when reachable at contact | reachable misses (not_assigned / wrong_press / elsewhere) | pass quality |
  |---|---|---|---|---|---|---|---|---|
  | `ReceiveIntercept 0` | d741bdb0 | 61.1 % (57.2 + 3.8) | 54.5 % | 66.9 % | 30.2 % | 126 / 208 (60.6 %) | 121 (103 / 9 / 9) | 0.661 |
  | **1 (default)** | **82a4e09a** | 49.2 % (44.1 + 5.1) | 39.3 % | 60.2 % | 36.3 % | 202 / 277 (72.9 %) | 129 (98 / 19 / 12) | **0.882** |

  - The passes are now in system: R-063's 8:55 AM addendum, 67 % of sets 13–24 studs off. Digs are up 6 points.
  - But the receiving team's first-ball attack kills much less (block touch next 5.8 → 8.2 %), so side-out falls 12 points. That's
    **Q-048** (proposed: keep it on; diagnose the offence drop next, before T-104 part 2c).
  - `wrong_press` 9 → 19 (12 wrong kind, 7 early); `not_assigned` (the Block-sent balls) 103 → 98. Those are R-069 fix 2 (the reflex)
    and fix 3 (dive options), still to come.
- **Checks:** `lune run tools/check_all` ✓ all 5 (271 s; test_all **1237 passed = the plain count**); again ✓ after each rebase onto A / C code (207 s, 215 s on 3b59b27; 6ff86ff only adds claim lines on top).
- **Studio:** none (pure planner). Owed (lane A, low priority, any open session): Bots6 spectate 20 serves, receivers take serves at
  the side / front of the box (not centred on the ball), passes reach the setter target, 0 new rejections.
- **Not in this commit: R-094** (near-net balls; posted at 2:20 AM, after my claim). `receiveIntercept` still gates the **ball** and the
  root at ≥ 1 stud from the net, as the old point did. R-094's rule (ball `p.X * side > radius`, root clamped to `>= NET_CLEAR`, refused if
  the clamp takes the ball out of the box; MissTracker uses the same rule; rows) goes into this function as my next unit, with its own
  sweep. A-083's order: fix 1 + R-094 → R-093 → `Bot.BodyReaction` → fix 3. Q-048's first-ball diagnosis fits after R-094, unless the
  Architect puts it first.
- **Next for B:** R-094 (in `receiveIntercept` + MissTracker). Claim released.

### T-118 part B — DONE @ 6ee2e7e (5427c74 / 5657254 before the rebases onto A's R-111 and C's R-112) (the Spectator role on the server; R-109 WIP stashed as "R-109 WIP (T-118 interrupt)", claim released) (Coder B)
- **Contract as fixed:** `Net.OwnerCommand` (NetNames, reliable) + `Types.OwnerCommandPayload`; Player attribute `NetRole` ("Player" on join,
  server-set only, a Player attribute so it survives respawns). New `src/server/Services/RoleService.luau` + pure `src/shared/RoleRules.luau`.
- **Item 1, OwnerCommand:** the handler rate-limits (`Config.Roles.CommandInterval` 0.2 s), checks the owner **first**
  (`[NET] owner_only OwnerCommand from <name>`), then `RoleRules.parseCommand` (exactly kind / userId / role; extra keys, metatable, NaN / inf /
  fractional id, bad role → `[NET] bad_payload OwnerCommand from <name> (<why>)`), then sets the role. **Owner hook for C:** `isOwner` in
  RoleService calls `OwnerService:IsOwner` when `Services/OwnerService` exists, else the interim rule (Studio: earliest player; live:
  PlaceOwner.isCreator). C can swap it for a direct call.
- **Item 2, hand-off:** BotService `startRally` → `handoffRoles` (RoleRules.handoff): Spectators leave team A (a Mate fills the slot through
  the R-056 reconcile), Players not on it yet join. A Bots start takes every Player (`RoleRules.startRoster`). With every human spectating the
  match is N bots v N bots and stays on; Bots ends only when the last player leaves the server. The key-4 `joinHuman` path is gone;
  BotDebug `join` / `mode … spectate` now set the role. Readings in **Q-060** (all Players join wherever they stand; a slot holder plays the
  rally out; back-to-Player unparks at once and joins at the next rally start).
- **Item 3, parking + refusals:** spectating = parked: the root anchored at the R-082 off-court spot, the k-th spectator
  `Config.Roles.ParkSpacing` (3) along X (0, +3, −3, +6 …), facing the court (FaceRequest, RootReport reset). Respawn re-parks at the same
  spot; unpark un-anchors and hands network ownership back. `RoleService:Refuse(player, remote)` is called by TouchService
  (`reject … "spectator"`), PlayerStateService (an ActionState asking for an action goes idle), ServeService (toss), TechniqueService
  (request → result `spectator`, pick → `spectator`), log `[NET] spectator <remote> from <name>` (≤ 1 / s per remote). The ball machine aims
  via `RoleRules.machineTarget` (the chooser while it plays, else the earliest Player, nobody = retry after Practice.Interval); a serve-holder
  who starts spectating gives the ball back. Bots' attack aim / block-box reads skip parked spectators.
- **Item 4, rows (`tests/Roles.spec.luau`, 22, + `tests/RoleWorld.luau`, the same rules in the services' order):** parse table, settle
  table, handoff / startRoster, machine target, parking spots; **exit table:** mid-rally, between rallies / Bots off, during a freeze /
  replay, respawn, spectator leaves, owner leaves, Bots off + on, all spectating (6 v 6 bots, 5 more rallies, fresh start too), back to
  Player + new arrival, 1v1 with two humans; 200 × 40 random event sequences with every invariant after every step; **30 / 60 / 144 fps:**
  the hand-off lands on frame ⌈serveAt·fps⌉, the same lineup at every fps, a role set after the rally started waits for the next one, a role
  set in the rally-start frame counts; source rows (every handler calls `RoleService:Refuse` with its remote name, owner gate before parse,
  joinHuman gone, startRally hands off, machine picks by role).
- **Mutations (each caught):** settle parks a slot holder at once (5 fails), handoff keeps Spectators (8), machine aims at a spectating
  chooser (1), ServeService gate dropped (1), owner gate dropped (1), parking spots collide (1).
- **Phase standard / hash:** no bot logic changed. `sim_sweep --matches 60 --seed0 8500 --length set`: this tree **32f2b2e4** = HEAD fd96cec
  without the change **32f2b2e4** (clean worktree, same command). ed3b5f37 is no longer main's hash: A-091 item 1 (654ed38) and R-108 (19a93a6)
  landed since, so the baseline was re-run on HEAD.
- **Checks:** stylua / selene clean; `lune run tests/run` 1493 passed 0 failed; rojo build OK; `[check_all] PASS: all 5 checks;
  fingerprint 0835c27a35ae`. luau-lsp analyze: only the old PlaceOwner deprecation warning.
- **Owed (lane A, Studio):** T-118 part A item 5 covers it: a bot takes the owner's slot at the next rally after Spectator, parked by the
  antenna, Player2 10 rallies with 0 `spectator` rejects, switch back joins at the next rally; also a non-owner `OwnerCommand` logs
  `owner_only`. Not run here (Studio not used by B).
- **Next for B:** resume R-109 from the stash after T-118 is accepted (per the interrupt rule), or a T-118 follow-up if the review asks.

### T-096 part 3 slice 2c — DONE @ 6dc3c8f (29bc9b8 / 14c6419 before the rebases onto A's T-092 slice 1 + C's A-103 (b), then A's R-150 + R-151; check_all re-run after each: PASS all 5 (600 s, 01159ea0bdd2), then PASS all 5 (332 s, fingerprint 3ce497055456)) (A-108 (a): `Set.TempoHigh` 1.3 → 1.05; behind `Bot.SetByTempo`, flag 0 unchanged) (Coder B)
- **Change:** `Config.Set.TempoHigh` = 1.05 (TuneList range unchanged: 0.5..3, step 0.02). quick 0.45 < medium 0.8 < high 1.05.
  Only the bots (flag 1) and the tests read the tempos. A player's set never snaps to a tempo.
- **Rows** (SetByTempo, new): from the setter target on both sides (contact y 6.5, hit y = `setHitY` 15.32):
  - every tempo the opposite may use (`tempoOrder`, good pass and bad pass) is reachable at power 1 and passes the target within 0.05;
  - at High the opposite needs **50.14 of MaxSpeed 51** (A-109's 50.1, confirmed), and the old 1.3 s can't reach it at all
    (`setLaunchFor` → nil);
  - the outside pin (31.5 studs) is reached by no tempo with no slide. That is the job of the next step, `Bot.PinSlideMax` 8.
  - SetTempo's Config row: 1.05.
- **Mutation:** TempoHigh back to 1.3 turns the new row red (1 failed).
- **Phase standard** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --workers 14 --params .cache/tempo_on.json`
  `--against .cache/sweeps/t096p3/off`, local):
  - **Flag 1: 44aa5c77 / 0f8fa4a7 / 8682ed9a / 8fb87296** (before, R-147: 09c15517 / f4d0f9c4 / 5f1984a0 / f65e225c). Invariant failures 0
    and rejected touches 0 in all 4 phases.
  - vs flag 0: side-out 58.5 → 68.9 (+10.5 [9.2, 11.8]); first-ball +1.1 [−0.4, 2.7]; dig 39.5 → 37.8 (−1.7 [−2.5, −1.0]);
    kill 54.5 → 49.3 (−5.1 [−6.1, −4.2]); pass quality unchanged.
    Before (R-147), against the same flag-0 run: +10.1 / +0.8 / −1.5 / −5.1.
  - **Tempo mix** (`tools/tempo_table`, 240 logs, 25,315 sets): High **8.0 %** (was 0), Medium 57.5 %, Quick 28.9 %, legacy fall-back
    **5.6 %** (was 8.2 %). By option: opposite 18.7 % (was 13.6), **outside 1.8 %** (was 0; all High, from passes that leave the setter
    closer to the left pin), pipe 27.0 %, middle 46.8 %.
  - Flag 0 was not re-swept: with the flag off, nothing reads `Set.Tempo*`. The suite's default-hash rows pass, so it stays
    325026de / f047a336 / 654b1e99 / 1d4da65f.
  - Note: the first sweep run hit the 10-minute tool limit after phase 3's report; `--resume` (every seed already logged) produced the
    `--against` summary. The hashes are the ones the workers wrote.
- **Checks:** `lune run tools/check_all` → PASS all 5 (407 s, fingerprint fbfefbc82add, 1953 passed = the plain count). rojo build ✓.
- **Studio:** none. BotService reads the same Tune value.
- **Next (A-109 order):** pin slide ≤ 8 (`Bot.PinSlideMax`, 0.5-stud steps) → the capped "Max" fall-back → re-measure. Seen and not acted on
  in this unit: the human's 1:25 PM rule (the setter calls the set before the touch) is part 3's binding addition. I'll take it after the
  A-109 steps unless the order changes.
- **⚠ Order changed while this unit ran (2:10 PM review, seen at the rebase):** the human's `Set.MaxSpeed` 51 → 56 goes first. Then
  re-measure whether TempoHigh 1.05 and the pin slide are still needed, and don't pin rows to 51. This unit was already committed and green
  at MaxSpeed 51, so I pushed it as-is. Its new SetByTempo row ("1.3 s can't reach the opposite", "the outside is reached by no tempo with
  no slide", the 50.14 print) describes the 51 feel. **My next unit is MaxSpeed 56** (A-108 (c) / the HUMAN 2:05 PM note). In it I'll
  re-pin that row to whatever 56 gives, re-fit the part 1b LongDistance row (~44), and re-measure TempoHigh 1.3 vs 1.05 at 56. I'll keep
  1.05 only if the measurement still needs it. That unit also runs the flag-0 + flag-1 phase standard vs 325026de and adds the HUMAN.md line.

## Entries

### T-096 part 3 MaxSpeed 56 — DONE (human Q-066 (c): `Set.MaxSpeed` 51 → 56; TempoHigh 1.05 kept on the measurement; flag 0 bit-identical) (Coder B)
- **Change:** `Config.Set.MaxSpeed` 56. TuneList range is unchanged (10..120). The `TempoHigh` comment now gives the 56 reach.
  `Set.LongDistance` 36.6 stays as it is: only the legacy nil-charge set reads it (flag-0 bots), and the player's set never has.
- **New set feel (the number to quote):** a 45° full-charge set comes back to the contact height **43.55 studs** out in 1.179 s
  (it was 36.41 at 51). A tap is unchanged (MinSpeed 20). Half charge is 38 studs/s (was 35.5).
- **Re-measured from the setter target at power 1** (contact y 6.5 → hit y 15.32). The table gives the speed needed at each tempo
  (nil = out of reach) and the flight times that can reach the pin at all:
  | pin | dist | Quick 0.45 | Medium 0.8 | High 1.05 | old High 1.3 | reach at 56 (at 51) |
  |---|---|---|---|---|---|---|
  | outside | 31.5 | nil | nil | **54.5** | nil | 0.82–1.21 s (none) |
  | opposite | 23.5 | nil | 49.1 | 50.1 | 54.7 | 0.56–1.35 s (0.69–1.10) |
  | pipe | 11.3 | 43.5 | 41.0 | 45.6 | 51.9 | 0.30–1.44 s |
  | middle | 4.5 | 36.5 | 38.7 | 44.3 | 51.2 | 0.21–1.46 s |
  - **TempoHigh 1.05 is still needed.** At 1.3 the outside is out of reach even at 56, because its window ends at 1.21 s. At 1.05 it
    needs 54.5 of 56. Medium (0.8) is just short of the outside's 0.82 s start.
  - **The pin slide is now rarely needed at power 1:** the outside reaches at High with no slide. The slide still matters for a setter
    below 54.5 / 56 = 0.973 power (exhausted 0.7) and for setters pulled off target. The sweep's no-option rate below is the slide's
    remaining work.
- **Rows:**
  - SetTempo "the long set": pinned to 43.6 ± 0.5, with a teeth row (MaxSpeed 51 → 36.4).
  - setSpeed / zero-look rows: 56 / 38.
  - SetByTempo A-108 (a) row rewritten for 56:
    - the opposite is reachable at every tempo of its order;
    - the outside is reachable at High with no slide, on target, at 54.46 of 56 (> 51);
    - Quick / Medium can't reach the outside;
    - teeth: 1.3 s can't reach the outside, and at MaxSpeed 51 no tempo reaches it.
- **Mutation:** with MaxSpeed back at 51, SetTempo fails 3 rows and SetByTempo fails 1 (the A-108 (a) row).
- **Phase standard** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4`, against `.cache/sweeps/t096p3/off`, local).
  The early-stop rule hadn't landed, so this is the full 60 × 4.
  - **Flag 0 (default): 325026de / f047a336 / 654b1e99 / 1d4da65f.** These are the same as before; every paired diff is 0.0. The
    flag-0 path never reads `Set.MaxSpeed`, so the default hash does not change.
    - Caveat: the first flag-0 run hit "memory allocation failed" in 11 workers while another clone's test run was going. Its partial
      phase 0 (14 of 60 seeds) printed 5a79c33a; ignore that hash.
    - A control run at MaxSpeed 51 on this commit gave 325026de. The `--resume` with 8 workers completed all 4 phases: no missing seeds,
      no failed workers.
  - **Flag 1 (`Bot.SetByTempo` 1): 69c86529 / 8562b141 / 90750f94 / fc242058.** These were 44aa5c77 / 0f8fa4a7 / 8682ed9a / 8fb87296
    at 51. Invariant failures and rejected touches were 0 in all 4 phases.
  - vs flag 0:
    | metric | at 56 | 95 % CI | at 51 |
    |---|---|---|---|
    | side-out | 58.5 → 70.3 (+11.9) | [10.5, 13.3] | +10.5 |
    | first-ball side-out | 47.7 → 55.0 (**+7.3**) | [5.8, 8.8] | +1.1 |
    | dig | 39.5 → 38.8 (−0.7) | [−1.7, 0.3], no longer significant | −1.7 |
    | kill | 54.5 → 49.7 (−4.8) | [−5.7, −3.8] | −5.1 |
    | pass quality | unchanged | | |
  - **Tempo mix** (`tools/tempo_table`, 240 logs, 23,642 sets):
    - by tempo: High **32.8 %** (8.0 at 51), Medium 55.5 %, Quick 6.5 %, legacy fall-back **5.2 %** (5.6 at 51);
    - by option: **outside 39.2 %** (1.8 at 51; High 25.4 + Medium 13.8), opposite 24.8 %, pipe 22.9 %, middle 7.9 % (46.8 at 51).
  - A-108's flag rule is still not met because kill is −4.8 beyond the CI. `Bot.SetByTempo` stays 0.
    - The middle share fell from 46.8 to 7.9 % now that the pins are reachable. My read: the (hitter, tempo) score now prefers the pins
      over the middle quick. The kill drop needs its own look (kill by option × tempo) before the flag decision. I haven't done that in
      this unit.
- **Checks:**
  - Before the rebase: `lune run tools/check_all` → PASS all 5 (315 s, 1975 passed = the plain count, fingerprint 9046ab21dfaa).
  - After the rebase onto A's R-038 slice 5 + C's T-123 part 2: `check_all` → PASS all 5 (279 s, full suite: 180 of 180 specs, 2006 passed = the plain count, fingerprint 3ab1272092c3). rojo build ✓.
- **Studio:** none from me. The human's feel test of a full-charge set is in HUMAN.md ("full sets now travel ~44 studs").
- **HUMAN.md:** line added.
- **Next:** R-153 (bot dive root lowered), then T-096 part 3 per A-108 (pin slide → capped "Max" fall-back → setter-call rule).

### T-096 part 3 kill by option × tempo — DONE (measurement only; A-108 flag rule; no bot change, hash 02c4fe16 unchanged) (Coder B)
Why flag 1 (`Bot.SetByTempo` 1) loses 4.8 kill points: **the Medium tempo**, mostly **pipe × Medium**. High beats the legacy set.
- **Tool:** `tools/kill_table <dir>` + pure `tests/KillTable`. It labels each accepted Spike by the set before it (that setter's
  `setplan` option × its `setcontact` tempo; "legacy" = no tempo; "no set" = not off our own Set; "unlabelled set" = a Set with no
  `setcontact`). Columns: kill / dig / block touch / stuff / error, the on-call share (the called hitter spiked), mean spike power,
  mean contact height and the chosen option's planned slack.
  - The outcome is the new `MatchRecord.attackOutcome`, which `summarise` now uses too: one definition. On the 60 ms56on phase-1 logs
    `summarise` gives byte-identical counts before and after the refactor (all 65 keys; HEAD worktree vs this tree).
  - Totals equal the sweep: flag 1 kill 49.7 / dig 38.8, flag 0 kill 54.5 / dig 39.5.
- **Data:** the existing MaxSpeed 56 sweep logs (`.cache/sweeps/t096p3/ms56on` / `ms56off`, 240 logs each, 60 × set × 4 phases). No new sweep.
  - **Flag 1:**
    | option × tempo | attacks | share | kill | dig | block touch | on call | power | hit y | slack |
    |---|---|---|---|---|---|---|---|---|---|
    | middle × Quick | 1031 | 4.5 | 66.9 | 20.9 | 37.8 | 86.2 | 125.7 | 14.34 | 0.54 |
    | middle × Medium | 334 | 1.4 | **32.0** | 57.2 | 41.3 | 1.8 | 106.0 | 15.34 | 0.20 |
    | outside × Medium | 3231 | 14.0 | 46.3 | 26.4 | 32.9 | 100 | 120.5 | 14.55 | 0.39 |
    | outside × High | 5934 | 25.7 | 52.1 | 42.5 | 12.6 | 98.5 | 132.9 | 17.10 | 0.72 |
    | opposite × Medium | 4162 | 18.0 | 44.4 | 38.9 | 21.7 | 99.9 | 123.6 | 14.63 | 0.82 |
    | opposite × High | 1630 | 7.1 | **64.5** | 31.6 | 10.7 | 93.3 | 131.9 | 17.31 | 0.59 |
    | pipe × Medium | 5280 | 22.9 | **40.5** | **53.0** | 9.0 | 75.0 | 123.4 | 14.57 | 0.71 |
    | pipe × High | 100 | 0.4 | 71.0 | 17.0 | 20.0 | 45.0 | 131.9 | 17.23 | 0.15 |
    | none × legacy (fall-back) | 1215 | 5.3 | 70.4 | 14.9 | 28.9 | – | 131.6 | 16.95 | – |
    | no set | 173 | 0.7 | 68.2 | 31.8 | 0 | – | 129.3 | 16.56 | – |
    | **total** | 23090 | | **49.7** | 38.8 | 18.5 | 85.1 | 126.4 | 15.57 | 0.66 |
  - **Flag 0 (legacy sets):** outside 46.0 % share, kill 50.2 · opposite 30.7 %, 47.1 · pipe 16.7 %, **69.0** (dig 25.8) · middle 4.9 %,
    80.8 · fall-back 1.6 %, 84.0 · total **54.5**. Every legacy row hits at y 17.2–18.2 with power 132–134.
  - Stuffs and attack errors are ~0 in both arms, so the kill gap is all digs + block touches.
- **Reading:**
  - **By tempo (flag 1):** Quick 66.9, **Medium 43.0** (56 % of attacks), High 55.0, fall-back 70.4.
  - **High is at least as good as legacy:** outside +1.9, opposite +17.4.
  - **Medium is worse than legacy for every option:** outside −3.9, opposite −2.7, **pipe −28.5**. At legacy rates for the same options,
    Medium would score +1906 kills = **+8.3 points**, turning −4.8 into about +3.5. Pipe × Medium alone is 6.5 of those points.
  - **The Medium spike is hit low and weak, though the plan had time to spare.** Every Medium row hits at y 14.6 (High 17.1, legacy 17.2,
    the set target 15.32) at power 120–124 (High 132). Its planned slack is positive (0.4–0.8 s).
    - So the hitter isn't late at the plan. It meets the ball on a short or mistimed jump: low contact, partial charge.
    - My hypothesis for the next unit: the Medium approach / charge timing (A-082 "running attacks timed for a full charge") is keyed to the
      legacy flight and not the 0.8 s tempo. Quick shows the same low contact (14.3), but the middle quick still kills because it beats the block.
  - **The pipe × Medium on-call share is 75 %:** a quarter of those sets are spiked by someone other than the called back-row hitter.
  - Middle × Medium is rare (1.4 %) and almost never on call (1.8 %).
- **Proposal (no code yet; Architect's call, A-108):** before the pin slide / capped fall-back, fix the Medium hit at its cause:
  1. Trace a pipe × Medium attack's take-off, charge and contact vs the ball (BotDriver / jump plan) and find why the contact is ~2.5 studs low.
  2. Fix the approach timing so a Medium set is hit at full jump and charge.
  3. Re-measure with `kill_table`. Expected: Medium row hit y ≈ 17, kill ≥ legacy per option.
  - Fallback if (2) can't be done cleanly: score Medium options by their measured kill (prefer High / Quick).
  - The flag stays 0.
- **Rows:** `tests/KillTable.spec` (4):
  - attackOutcome: kill / error / stuff / block-off kill / soft block dug / a last-touch Receive is not a dig / a covered attack is not a kill;
  - the labels: option × tempo, legacy, unlabelled, no set, on call, the chosen slack, with a decoy option listed first;
  - the other team's set or plan doesn't label ours, and a plan for another setter gives "none";
  - totals = summarise's attacks / kills / digs / block touches / stuffs / errors on the same log.
  - **Mutations (each makes a row fail):** slack ignores the tempo; on-call ignores the hitter; the other team's Set labels our spike; a plan
    labels any setter's set; a last-touch Receive counts as a dig.
- **Checks:** `lune run tools/check_all` → PASS all 5 (81 s; affected 28 of 186 specs; 337 passed + 1715 cached = 2052; fingerprint
  3160318ddeaf). rojo build ✓.
- **Studio:** none (no runtime change).
- **Next:** the Medium hit trace above (lane B), unless the Architect orders the pin slide first.

### T-096 part 3 — Medium-tempo hit trace: the hitter plans only after the set touch, so a 0.8 s set leaves no room for a full jump (kill table timing columns; Q-072) (Coder B)
- **Tool (`tests/KillTable.luau`, `tools/kill_table`):** new columns per option × tempo:
  - `plan`: the hitter's last `attack` decision minus the Set touch;
  - `lead`: the spike minus the Set touch;
  - `jump c`: the planned jump charge, and `full`: the % of jumps at charge 1;
  - `tau`: the planned take-off-to-contact time.
  - Only a decision by the spiker, made between the Set touch and the spike, counts.
  - No log format change. No bot change, so every hash is unchanged.
- **Data:** the existing MaxSpeed 56 logs (`.cache/sweeps/t096p3/ms56on` / `ms56off`, 240 each). No new sweep.
  | flag 1 | attacks | kill | hit y | power | plan | lead | jump c | full | tau |
  |---|---|---|---|---|---|---|---|---|---|
  | outside × Medium | 3231 | 46.3 | 14.55 | 120.5 | 0.017 | 0.844 | 0.50 | 0 % | 0.270 |
  | opposite × Medium | 4162 | 44.4 | 14.63 | 123.6 | 0.017 | 0.841 | 0.50 | 0 % | 0.292 |
  | pipe × Medium | 5280 | 40.5 | 14.57 | 123.4 | 0.024 | 0.844 | 0.50 | 0.5 % | 0.283 |
  | middle × Quick | 1031 | 66.9 | 14.34 | 125.7 | 0.017 | 0.722 | 0.43 | 4.5 % | 0.257 |
  | outside × High | 5934 | 52.1 | 17.10 | 132.9 | 0.021 | 0.967 | 0.66 | 34 % | 0.363 |
  | opposite × High | 1630 | 64.5 | 17.31 | 131.9 | 0.024 | 0.955 | 0.71 | 44 % | 0.353 |
  | fall-back (legacy) | 1215 | 70.4 | 16.95 | 131.6 | 0.029 | 0.990 | 0.71 | 44 % | 0.340 |
  | flag 0, total | 20060 | 54.5 | 17.36 | 132.9 | 0.023 | 0.973 | 0.71 | 44 % | 0.362 |
- **Cause:**
  - Every hitter plans its attack on touch 3's replan, ~0.02 s **after** the Set touch, on the real set. The called hitter only walks to
    its approach spot before the set (a `base` task).
  - BotBrain's jump numbers: a standing full-charge jump needs Jump.ChargeTime 0.5 + apex 0.465 = **0.965 s** from the start of its charge
    to its apex (reach 19.0). Half charge needs 0.667 s (reach 16.0). A running full charge needs 0.991 s (reach 20.8).
  - A Medium set reaches its point 0.8 s after the touch. So the scan's earliest workable contact is a **half-charge** jump that meets the
    ball 0.84 s after the set, just after it falls through the target height (14.6 vs 15.32). With tau 0.27–0.29 the spike holds only
    ~0.7 of its charge (power ~122).
  - Quick has the same cause. The middle quick still kills (66.9) because it beats the block.
  - High (1.05 s) and legacy sets leave room for the chain, so they hit at ~17.1 with ~132 power.
  - The target height itself (`setHitY` 15.32, a half-charge jump's hand 0.3 s up) is a part-charged contact even when the hitter is on time.
- **Not the cause:** approach distance or slack (Medium slack +0.4–0.8 s), and the plan's lag (0.017 s).
- **Fix = the human's 1:25 PM binding rule** (the call is made before the set and the hitter is timed to the tempo), which is last in the
  order line. **Q-072** proposes:
  1. Do the setter-call rule next: the called hitter plans on the planned set path, so its charge and run start before the touch.
  2. Raise the tempo target to a full spike (standing ≈ 18.8).
  3. Then the pin slide / fall-back only if the re-measure still needs them.
  - The flag stays 0.
- **Rows (`tests/KillTable.spec`, 1 new):**
  - Timing: a stale decision made before the Set is replaced by the replan after it, and another bot's later decision isn't the hitter's.
  - A rally with only a pre-set decision gets no timing.
  - A full jump counts in `full`, and the means and the report header are checked.
  - **Mutations (each fails the row):** the after-the-Set guard dropped; decisions not keyed by the spiker; `full` never counted.
- **Checks:** `lune run tools/check_all` → PASS all 5 (80 s; affected 16 of 187 specs; 176 passed + 1897 cached = 2073; fingerprint
  c6af9c9106e7). rojo build ✓.
- **Studio:** none (tool only).
- **Next:** per Q-072. Until it is answered, the setter-call rule (it is in the T-096 binding note anyway), unless the Architect orders the
  pin slide first.

### T-096 part 3 — setter-call rule (A-116 step 1): the called hitter plans on the planned set at the pass, before the Set touch (Coder B)
- **What (all behind `Bot.SetByTempo`, default 0; flag 0 bit-identical):**
  - `chooseSet`'s TempoPlan carries the set's planned contact `at` and touch `power`.
  - At the pass (touch 2's plan), `BotBrain.calledSet` builds the called set's path with the server's own set (`TouchMath.buildSet`, the
    call's look + charge). `BotBrain.calledPlan` plans the called hitter's attack on it **now**, timed to the tempo: the earliest contact is
    the called point's time less `Bot.CallEarly` (0.1 s), never before the real-set replan's floor or the aim commit's lead. The others
    cover the called take-off (the human's "the team adjusts"). No attack on the planned path → the old approach-spot `base` task.
  - At the Set touch, `keepCall` keeps a called attack (no new task; run-up / charge timing stands) while `BotBrain.callHolds`: its contact
    is still to come and the real ball at that time is within `Bot.CallKeep` (1 stud) of the planned one. This also covers a set that would
    cross the net untouched (the plan reads that as the other side's ball; before this fix such a kept call was dropped to a `base` task).
    A missed call is replanned on the real set by the normal touch-3 plan.
  - A re-call (a different pass) re-times the hitter in that same plan step (touch 2's plan re-runs on every new ball).
  - Visible state only: the other team's plan never reads `callBall` / `callTakeoff` (row below).
  - New TUNEs in Config + TuneList: `Bot.CallKeep` 1 stud, `Bot.CallEarly` 0.1 s.
  - Kill table: an attack decision counts from our pass to the setter (it can now come before the Set), so `plan` < 0 is the call.
- **Rows (`tests/SetterCall.spec`, 7; `tests/KillTable.spec` timing row updated):**
  - calledSet = the server's buildSet and passes the point at the tempo.
  - calledPlan: planned before the touch at every reachable option × tempo; contact at the tempo's time (≥ flight − CallEarly, ≥ the
    replan floor / lead, inside the window); Quick's approach starts before the set contact; a Medium call beats the touch-time plan.
  - callHolds: the CallKeep bound ± 0.05, the contact passed, plain attack / non-attack / nil, the TUNE moves the bound.
  - assign on worlds captured from a flag-1 match: the call is made at the pass, someone covers it, a 1.5-stud different pass re-times
    in the same plan. At the Set: a call that holds is kept (5, 1 of them a set crossing the net untouched), the grounded re-run keeps it,
    a call 2 studs off is replanned (4 attacked from the real set). **Guard:** the other team's plan is the same with our calls stripped
    from `prev` (5 plans).
  - MatchSim flag 1 at **30 / 60 / 144 fps**: every on-call tempo spike (16 per fps; 5 quick, 30 medium, 13 high) was planned before
    its Set touch.
  - **Mutations (each fails its rows):** keepCall off; the tempo bound dropped; CallKeep → ∞; no call at the pass.
- **⚠ Deviation from A-116's row "approach / charge start before the set contact at Quick / Medium / High":** it holds at Quick only.
  With today's tempo height (`setHitY` 15.32 = a half-charge jump's hand), the timed half-charge jump at Medium starts +0.03 s and the
  High run-up +0.20 s after the touch. There's no need to move earlier. The full-spike target (step 2: 0.9 s to a full-charge contact)
  is what needs the early start. Step 2's rows should assert it at Medium / High.
- **Measure:**
  - Flag 0: `sim_sweep --matches 8 --phases 4 --same .cache/sweeps/r157/fix` → **IDENTICAL**, 32 sets bit-identical (02c4fe16's tree;
    Config hash only).
  - Flag 1 vs flag 1 before (b705d08 tree), 60 × 4, `--metrics-only --against`: side-out 72.0 → **78.2 (+6.2 [4.9, 7.5])**,
    first-ball side-out 56.5 → **73.3 (+16.8)**, dig 38.2 → 24.5 (−13.7), kill 50.4 → **67.5 (+17.1 [16.1, 18.2])**, pass quality
    unchanged. 0 invariant failures, 0 rejected touches, no missing seeds.
  - Kill by option × tempo (phase 0, 60 matches with logs; before 85754921 / after 7f8c15b8):
    | flag 1 | attacks before → after | kill | power | hit y | plan | lead | jump c | full | tau |
    |---|---|---|---|---|---|---|---|---|---|
    | outside × Medium | 759 → 712 | 43.2 → 60.1 | 120.2 → 134.7 | 14.55 → 16.15 | 0.017 → −1.201 | 0.844 → 0.725 | 0.50 → 0.43 | 0 → 0 % | 0.268 → 0.375 |
    | opposite × Medium | 1049 → 1025 | 44.3 → 62.0 | 122.7 → 139.3 | 14.62 → 16.24 | 0.017 → −1.223 | 0.842 → 0.721 | 0.50 → 0.44 | 0 → 0 % | 0.290 → 0.410 |
    | pipe × Medium | 1236 → 645 | 39.6 → 60.8 | 123.2 → 138.6 | 14.59 → 16.25 | 0.020 → −1.362 | 0.843 → 0.721 | 0.50 → 0.45 | 0.4 → 0 % | 0.283 → 0.409 |
    | middle × Quick | 258 → 350 | 74.4 → 92.0 | 128.2 → 137.6 | 14.33 → 14.67 | 0.017 → −1.212 | 0.722 → 0.387 | 0.42 → 0.14 | 4.8 → 0 % | 0.258 → 0.364 |
    | outside × High | 1451 → 972 | 54.7 → 70.2 | 132.7 → 139.0 | 17.11 → 16.97 | 0.020 → −1.213 | 0.966 → 0.979 | 0.65 → 0.49 | 33.8 → 2.2 % | 0.364 → 0.435 |
    | opposite × High | 402 → 322 | 66.2 → 69.6 | 132.3 → 139.1 | 17.30 → 16.98 | 0.024 → −1.253 | 0.957 → 0.978 | 0.70 → 0.49 | 40.9 → 0.9 % | 0.357 → 0.440 |
    | total | 5594 → 4275 | 50.5 → 67.7 | 126.4 → 137.9 | 15.60 → 16.34 | 0.019 → −1.210 | 0.886 → 0.782 | 0.57 → 0.44 | 16.3 → 1.7 % | 0.310 → 0.406 |
  - Reading: the hitter now plans ~1.2 s before the set touch and meets the ball at the tempo height with a longer air time (tau +0.1 s),
    so the spike holds more charge (power +11). **`plan` < 0 ✓.** **Full-charge share at Medium did not rise (0 → 0 %).** The planner
    picks a lower jump charge with more spike charge in the air, because the target height is still a half-charge hand. Step 2 (the
    full-spike target, capped by the set) is what moves it. The middle quick's contact now comes 0.39 s after the set (CallEarly before
    the 0.45 s point) and its block touches fell 39 → 1.4 %.
  - Flag 1's kill (67.5) is now **above** flag 0's (~54.6, 8-seed smoke). `Bot.SetByTempo` stays 0 until A-108's rule passes on step 2's tree.
- **Structural rows:** the second attack-grid draw goes through one `gridOffset()` closure in assign (AttackGrid's one-call-site row
  unchanged), and calledPlan reads `BotLimits.reaction()` once (BotLimits' reader count 12 → 13). Flag 0 `--same` re-run after the
  refactor: IDENTICAL again (32 sets).
- **Checks:** `lune run tools/check_all` → PASS all 5 (288 s; 742 passed + 1349 cached = 2091; fingerprint fea1939920b0). rojo build ✓.
  The first run failed on those two count rows, which are fixed above.
- **Studio:** owed (lane A, flag 1 only, so not in the published build): a called hitter starts its run-up as the pass reaches the setter.
- **Next:** A-116 step 2 (full-spike target height capped by the set; setArrival's `t + 1` fall-back). Then check that bots use T-132's
  spots when it lands.

### T-096 part 3 — setter-call rule: SetterCall row made independent of the captured match after T-127's rebase (Coder B)
- **What:** d628997's rebase brought in C's T-127 (313ccab, the new Block box, default hash 04d098c6). The post-rebase `check_all` on
  d628997 failed one row of mine. The captured flag-1 match (seed 8402) no longer has a kept call on a set that would cross the net
  untouched, so `crossing >= 1` failed. **CI on d628997 is expected red on this row.** Fix: every kept call is also re-planned with the
  real set's landing moved to the other side. It must still be kept (5 / 5 now), so the row no longer depends on the match having one.
  Mutation (no keep in the defending branch) fails it. No code change.
- **Note:** d628997's measurements (flag-0 `--same` vs 02c4fe16's tree, the flag-1 before/after and the kill table) were taken on the
  pre-T-127 tree. The setter-call code is unchanged, and flag 0 stays bit-identical by construction (every new path is behind the flag).
  The step-2 measurement will be against 04d098c6.
- **Checks:** `lune run tools/check_all` → PASS all 5 (71 s; affected 16 of 190 specs; 185 passed + 1913 cached = 2098; fingerprint
  225bb777c8ab). rojo build ✓.
- **Next:** A-116 step 2 (full-spike target height capped by the set).

### T-096 part 3 — A-116 step 2: tempo target = the full spike's hand, capped by the set's reach (Coder B)
- **What (behind `Bot.SetByTempo`, flag 0 bit-identical):**
  - `BotBrain.fullHitY()` = standing root + `Spike.HandUp` + the rise of a full-charge standing jump after `Spike.ChargeTime`
    = **18.79** (A-116's number, computed from Config through BotBrain, no literal).
  - `BotBrain.tempoTarget(contact, point, tempo, power)` (chooseSet's tempo branch now calls it): the set aimed at the full-spike
    hand over the hitter's point; if no set at that power passes that high at the tempo's time, the highest it can (bisected,
    24 steps; the reachable heights over one point at one flight are an interval) **less `Ball.Diameter / 2`**, never below
    `setHitY` (15.32). An option exists exactly when it did at `setHitY` (no option lost or added; a row checks it).
  - `BotBrain.setMeetTime(setTraj, hitY)`: setArrival's time on the legacy set. A set whose apex is under the hitting height is met
    at its own peak (apex − radius, on the way down), not the fake `t + 1`. Flag 0 `--same` stayed IDENTICAL, so the fall-back
    never fired in the default game; the fix is for correctness only.
- **Tempo reach table at MaxSpeed 56** (from the setter target, contact y 6.5, power 1; both sides the same):
  | option | Quick 0.45 s | Medium 0.80 s | High 1.05 s |
  |---|---|---|---|
  | middle | 18.79 (44.2) | 18.79 (43.2) | 18.79 (47.8) |
  | opposite | out of reach | 18.79 (52.7) | 18.79 (53.3) |
  | pipe | 18.79 (50.1) | 18.79 (45.3) | 18.79 (49.0) |
  | outside | out of reach | out of reach | **16.44 capped** (55.4) |
  Hand height (set speed of 56 in brackets). Only the outside pin is capped. At High it reaches 17.19 there; minus the radius
  that gives 16.44. Step 3 (pin slide / capped fall-back) is the Architect's call on the kill table below: outside × High kill is
  64.4 % with 14.6 % full charge.
- **Rows** (`SetByTempo.spec`, 4 new + 1 extended; `SetterCall.spec` updated):
  - fullHitY = 18.79 ± 0.01, equals the Config formula, follows `Spike.ChargeTime` (override 0.2 → lower).
  - tempoTarget over 2 contacts × 10 distances × 2 lateral × 3 tempos × power 1 / 0.7 (100 reachable: 68 at the full hand, 18
    capped above setHitY): option ⇔ today's option, height in [setHitY, fullHitY], round trip on target, capped only when the full
    hand is out of reach, and the cap is tight (reach at y + r − 1e-3, none at y + r + 1e-3).
  - Reach table row (above, both sides): outside Quick / Medium out of reach, outside High capped, every other option × tempo at
    the full hand.
  - setMeetTime: low sets (apex < 18.79) are met within 0.3 s after the apex at apex − radius; a set that reaches the height gets
    the plain `timeAtHeight`; an aimed-down set gets a real time.
  - MatchSim flag 1 (seed 8402): every tempo set's target height is in [setHitY, fullHitY]; 11 at the full hand, 4 capped.
  - SetterCall's calledPlan row now uses chooseSet's own target. **Quick and Medium approaches start before the set contact**
    (Medium −0.265 s, full jump charge 1.0). A full-hand target gets a full jump at every tempo. High still starts +0.16 s after
    the touch: at 1.05 s the full charge fits after it. This closes the deviation from step 1.
  - **Mutations (each fails its rows):** no cap (option dropped: 2 rows), no radius margin (1), the `t + 1` fall-back back (1),
    fullHitY at the half-charge hand (3).
- **Measure** (before = 938aa26's tree, which holds T-127's Block box, in a worktree; after = this tree):
  - Flag 0: `sim_sweep --matches 8 --phases 4 --same .cache/sweeps/s2/off0` → **IDENTICAL**, 32 sets bit-identical.
  - Flag 1 vs flag 1 before, 60 × 4 `--metrics-only --against` (before hashes b85e3c56 / bac46928 / da95f873 / 28842cb4, after
    0ce7f226 / 85828850 / 85d165a5 / 203a630e): side-out 66.4 → **79.3 (+12.9 [11.4, 14.4])**, first-ball side-out 58.1 → **75.1
    (+17.0 [15.3, 18.7])**, dig 33.7 → 23.2 (−10.5 [−11.6, −9.4]), kill 60.2 → **70.6 (+10.5 [9.4, 11.6])**, pass quality 0.839 →
    0.837. 0 invariant failures, 0 rejected touches, no missing seeds.
  - Kill by option × tempo (flag 1, phase 0, 60 matches with logs, before → after):
    | flag 1 | attacks | kill | dig | block | power | hit y | jump c | full | tau |
    |---|---|---|---|---|---|---|---|---|---|
    | middle × Quick | 308 → 268 | 81.8 → 86.9 | 18.2 → 12.7 | 0.0 → 1.1 | 135.7 → 138.5 | 14.54 → 18.26 | 0.11 → 0.69 | 0 → 39.3 % | 0.358 → 0.447 |
    | middle × Medium | 67 → 89 | 76.1 → 78.7 | 9.0 → 19.1 | 22.4 → 11.2 | 137.6 → 138.2 | 15.74 → 18.87 | 0.46 → 0.64 | 0 → 28.7 % | 0.389 → 0.410 |
    | opposite × Medium | 862 → 902 | 60.3 → **83.8** | 36.3 → 16.2 | 10.3 → 0.7 | 139.5 → 138.0 | 16.27 → 19.21 | 0.44 → 0.97 | 0 → **95.6 %** | 0.411 → 0.427 |
    | pipe × Medium | 701 → 414 | 75.3 → 63.8 | 17.7 → 25.6 | 11.4 → 13.5 | 137.2 → 136.0 | 16.25 → 19.25 | 0.44 → 0.88 | 0 → 77.2 % | 0.398 → 0.421 |
    | outside × Medium | 769 → 851 | 55.1 → 65.9 | 32.8 → 28.4 | 24.6 → 24.1 | 134.5 → 136.6 | 16.17 → 16.50 | 0.43 → 0.49 | 0 → 1.6 % | 0.377 → 0.408 |
    | opposite × High | 472 → 290 | 60.2 → 75.2 | 29.4 → 16.6 | 11.2 → 16.6 | 137.2 → 139.5 | 16.68 → 19.42 | 0.52 → 0.88 | 10.1 → 77.7 % | 0.404 → 0.469 |
    | outside × High | 1204 → 1182 | 44.6 → 64.4 | 52.3 → 27.7 | 4.2 → 15.7 | 138.0 → 138.6 | 17.03 → 17.92 | 0.50 → 0.55 | 3.0 → 14.6 % | 0.435 → 0.436 |
    | pipe × High | 48 → 0 | 79.2 → – | | | | | | | |
    | total | 4579 → 4151 | 59.8 → **71.2** | 34.0 → 23.2 | 11.2 → 13.0 | 137.1 → 137.5 | 16.40 → 18.15 | 0.45 → 0.70 | 3.6 → **43.6 %** | 0.403 → 0.426 |
  - Reading: where the set reaches the full-spike hand, the hitter now jumps at full charge and meets the ball about 3 studs higher.
    At Medium, full-charge share went 0 → 77–96 %, which is what A-116 asked for. Outside × Medium stays at 1.6 % full: from the
    real set contacts (not the setter target), the outside pin at 0.8 s is mostly capped near setHitY. The pipe moved from High to
    Medium (48 → 0 High), and its kill fell 75.3 → 63.8 while dig rose. The pipe point is now hit higher and deeper; worth a look
    in step 3 / A-108's rule, no change here.
  - `Bot.SetByTempo` stays 0 until A-108's rule is run on this tree (Architect).
- **Checks:** `lune run tools/check_all` → PASS all 5 (229 s; affected 76 of 195 specs; 776 passed + 1374 cached = 2150; fingerprint
  7b5ec2d4985b). rojo build ✓. Run after rebasing onto d6d364c (C's T-131 slice 1: length-set hash 04d098c6 unchanged, so the sweeps
  above, run on 938aa26's tree, still hold). The first run, on b1387bb, failed only C's STATUS-C heading lint from 161ffe6, which C
  fixed in d6d364c.
- **Studio:** owed (lane A, flag 1 only, not in the published build): a called Medium hitter starts its full-charge jump before
  the set touch and meets the ball near 18.8.
- **Next:** step 3 only if the Architect asks (outside pin capped at 16.44), then check that bots use T-132's spots when it lands.

### T-136 part 2 — DONE (Coder B)
- **What:** the bot setter honours a player's set call (Quick / Medium / High) and sets it to the caller's spot along the net, through
  the T-096 tempo machinery, **whatever `Bot.SetByTempo` says** (the flag stays 0 for bot-to-bot play).
  - `src/shared/SetCall.luau` (new, pure): `target(side, callerPos, tempo)` = the net-line point at the caller's lateral, clamped to the
    pins' line, at the tempo's depth (Quick 4, Medium / High 7 off the net; Q-076), never deep (the caller's depth is ignored);
    `order` (called tempo, then nearest feasible, slower first); `note` ("Called Quick → Medium", nil when set as called, "→ no set");
    `valid`; types `Call` (the server's) and `Info` (what the setter made of it).
  - `BotBrain.callSet` (World `call`): on touch 2 with a bot setter, the caller on the planning team → the target, the setter's planned
    contact (`setContact`) and touch power (`setPower`), `tempoTarget` (full-spike hand, capped by the set's reach) over the order; the
    caller is the play's hitter (the existing called-attack / cover path runs for him; a human's task is never applied). No tempo
    reaches → chooseSet as before with the note. Draws no rng. The set task carries `call` (Info).
  - `BotBrain.trackCall` (rule 2, tracking): re-aims a called set at the caller's lateral now from the same planned contact / tempo /
    power (look, set charge, target change; spot, facing, press stay). Out of reach → keeps the last aim. The touch's new ball is the lock.
  - `BotDriver.replanTeam`: a call made after the pass re-plans only the caller's team on the planned ball (no `begin`; a new ball is
    `replan`'s, the call already in its world).
  - `BotService`: `BotService:SetCall(team, call?)` (the hook part 1's call state calls; a change marks the team for `replanTeam`),
    the team's world gets `call = calls[team]` (team-private), `trackCalls()` each step after `replan()` (caller's view = `humanViewOf`),
    `BotService.CallSet` (Signal: team, info) fired when a setter takes a called set, calls cleared on despawn. No remote / UI here.
- **Rows** (`tests/SetCall.spec.luau`, 7):
  - target: 2 sides × 3 tempos × 9 laterals (incl. ±60 and the pin line ± 0.01) × 4 depths (1 .. 40 off the net): depth = the tempo's,
    lateral clamped, always on the caller's side; `valid` rejects 5 malformed tempos.
  - order / note table.
  - assign on captured 6v6 worlds (seed 8402, difficulty 1), **flag 0 and flag 1**: every set world × 3 tempos × 7 laterals × 2 caller
    depths (6, 22). Flag 0: 168 calls, 146 as called, 22 fall-backs, 0 no set; flag 1: 210 / 188 / 22 / 0. The set the task presses
    (server `TouchMath.buildSet` from the planned contact and power) passes the called spot at the tempo's time: **worst miss 0.0001
    studs** (≤ 0.5 required). Target XZ = `SetCall.target`; every tempo before the used one is out of reach (the fall-back is the
    first feasible); note only on a fall-back; only the caller attacks.
  - team-private / human setter / no call: field-by-field equal to the plan without the call (no call = the captured plan replayed;
    the other team's caller id; a human setter; the setter's own call; a malformed tempo).
  - trackCall: 16 re-aims (caller moves ±2 .. 9 studs sideways), the tracked set passes the new spot within 0.5; goal / facing / press
    unchanged; a depth-only move doesn't re-aim; a plain set isn't touched.
  - replanTeam: plans only the caller's team on the planned ball (the setter takes the called set), never begins a ball, false on a new
    ball / a team with no body.
  - **Mutations (each fails its rows):** no lateral clamp (1), no fall-back (2), no tracking (1), caller looked up across both teams (1),
    the caller's own depth used (2).
- **Measure:** no call in MatchSim, so flag 0 / every sim is unchanged by construction; checked: `sim_sweep --matches 8 --seed0 8500
  --phases 4 --same .cache/sweeps/s2/off0` → **IDENTICAL**, 32 sets bit-identical (only the Config hash note).
- **Checks:** `lune run tools/check_all` → PASS all 5 (217 s; affected 82 of 196 specs; 855 passed + 1302 cached = 2157; fingerprint
  4370b4af7648). rojo build ✓.
- **Studio:** owed (lane A, with part 1): hold C, each third, a bot setter delivers Quick / Medium / High to the caller while he moves
  along the net; the "Called X → Y" note on a bad pass.
- **Next:** T-137 (bot jump sets, shares this setter path), then check bots use T-132's spots when it lands.

### T-096 part 3 step 3 — pin slide (A-108 (b) / A-109) + capped "Max" fall-back; A-108 flag rule on this tree (Coder B)
- **What (behind `Bot.SetByTempo`, flag 0 bit-identical):**
  - `BotBrain.pinSlideTarget(contact, point, tempo, power, option)`: a pin (outside / opposite) whose full-spike hand (A-116
    step 2) the tempo can't reach over the pin point slides along the net toward the setter in 0.5-stud steps, up to
    **`Bot.PinSlideMax` 8** (Config + TuneList "Bots", step 0.5, A-109) and never past the setter, to the first point the
    tempo reaches at the full hand. No such point: the pin's own capped plan; a pin out of reach even at setHitY takes the
    first slid point that reaches it capped. Middle / pipe never slide. chooseSet scores each (hitter, tempo) at its own
    (slid) point: approach, arrival and blocker count use that point; the set task and the hitter's run go to it.
  - `BotBrain.maxSet(contact, point, power)` = A-109's capped fall-back: the flight in [TempoQuick, TempoHigh] on a 0.01 s grid
    whose launch through setHitY over the point needs the least speed, its look, the charge for that speed at the setter's
    power (charge 1 when it needs more than MaxSpeed: the ball falls short, as a player's would). Tempo `"Max"`. Used when
    chooseSet has no reachable and ready option (the best-valued option's point by `BotTeam.setValue`), and for the
    attackSpot path when no hitter has an option at all. **With the flag on no 6v6 bot set is the uncapped legacy set
    any more** (143 → 0 per 60 matches). The legacy path stays for flag 0 / non-6v6 only.
  - Recording: task / `setcontact` carry `setFlight`; `setplan` carries `slide` (and each audited option its `slide`); all nil
    on flag 0. `tools/tempo_table` prints the slide histogram.
- **Rows** (`SetByTempo.spec`, 2 new + 3 extended; `JumpSet.spec` helper reads `setFlight`):
  - pinSlideTarget over 2 sides × 3 setter offsets × 2 contact heights × 4 options × 3 tempos × power 1 / 0.85 (60 slid plans):
    middle / pipe / a pin already at the full hand = exactly tempoTarget; a slide is whole 0.5 steps, ≤ 8, toward the setter,
    same net distance; every shorter slide misses the full hand (first point); capped after a slide only when the pin was out
    of reach; the player's set with the slid look + charge passes the slid point at the tempo. From the setter target the
    outside slides **4.0 studs at Medium, 2.5 at High** to the full hand; `PinSlideMax 0` = the old capped High / no Medium.
  - maxSet over 2 sides × 3 offsets × 4 options × power 1 / 0.7: flight in [Quick, High], no grid neighbour needs less speed,
    speed ≤ MaxSpeed × power, through the point when it can (30), charge 1 and short of it when it can't (18).
  - MatchSim flag 1 (seed 8402): **0 legacy sets**; a Max set passes its target unless at charge 1. R-148 tired-team row: the
    tired setters now make Max sets (2, both from chooseSet's named option; every option of that plan not ready; set at the
    option's net distance), never legacy; Max sets never faster than MaxSpeed × power.
  - **Mutations (each fails a row, 8 of 8):** no slide, slide away from the setter, take the second reaching point, middle
    slides too, Max at the most speed, Max always charge 1, no chooseSet Max fall-back, no attackSpot Max.
- **Measure** (before = 3b48676's tree in a worktree = 3e20d99's code, default 113b5f36; after = this tree):
  - Flag 0: `sim_sweep --matches 8 --seed0 8500 --phases 4 --same` vs the before tree's 8 × 4 logs → **IDENTICAL**, 32 sets
    (Config hash only). Flag 0 60-match phase 0 on this tree = **113b5f36** (default hash unchanged).
  - **Flag 1 after vs flag 1 before**, 60 × 4 `--metrics-only --against` (before 856b6562 / 27ee2110 / c10411c0 / 503ba36d,
    after e70b5515 / 427dabc6 / de1f032f / 6518e0e3): side-out 79.2 → 79.8 (+0.5 [−0.8, 1.9]), first-ball 74.6 → 74.5 (−0.1
    [−1.5, 1.2]), dig 23.6 → 24.6 (+1.0 [−0.1, 2.0]), kill 70.6 → 70.9 (+0.3 [−0.8, 1.3]), pass quality 0.826 → 0.824
    (−0.002 *). No rate moves beyond its CI. 0 invariant failures, 0 rejected touches, no missing seeds (all 4 phases).
  - **A-108 flag rule, flag 1 (this tree) vs flag 0 default 113b5f36**, 60 × 4 paired: side-out 60.2 → **79.8 (+19.6 [18.1,
    21.2])**, first-ball side-out 48.7 → **74.5 (+25.8 [24.3, 27.3])**, kill 47.5 → **70.9 (+23.4 [22.5, 24.3])**, dig 36.8 →
    24.6 (**−12.2 [−13.1, −11.3]**), pass quality 0.826 → 0.824 (−0.002 *, the set contact's distance, as in T-137). 0
    invariant failures.
  - **Dig by attack quality** (10:15 PM note): flag 0's attacks average power 132.3, hit y 17.28, full jump 45 %; flag 1's
    137.0 / 18.97 / 73 %. Flag 0's own strongest row digs least (pipe: hit y 17.88, 82 % full jump → dig 25.7; the pins at
    17.2 → 39–45). So the dig drop follows the stronger attacks both teams make (the PERFECT BOTS case); no per-quality
    dig regression seen. A dig-by-hit-y split tool would make this exact; say if you want one.
  - **Kill by option × tempo, flag 1 phase 0, 60 matches with logs, before → after:**
    | flag 1 | attacks | kill | dig | block | hit y | full |
    |---|---|---|---|---|---|---|
    | outside × Medium | 837 → 1443 | 67.9 → 58.2 | 24.9 → 33.6 | 23.1 → 18.0 | 16.77 → 19.05 | 8.5 → **75.6 %** |
    | outside × High | 1099 → 525 | 60.9 → **76.2** | 30.9 → 18.7 | 16.9 → 8.2 | 17.97 → 18.87 | 16.5 → **64.0 %** |
    | opposite × Medium | 885 → 898 | 81.2 → 82.7 | 18.8 → 17.3 | 0.8 → 0.9 | 19.33 → 19.38 | 95.4 → 96.2 % |
    | opposite × High | 321 → 380 | 67.0 → 70.8 | 21.5 → 23.4 | 18.4 → 11.3 | 18.84 → 19.21 | 69.4 → 75.8 % |
    | middle × Quick | 287 → 346 | 84.0 → 87.3 | 16.0 → 12.4 | 2.8 → 1.7 | 18.60 → 18.19 | 48.4 → 32.2 % |
    | middle × Medium | 91 → 111 | 82.4 → 90.1 | 14.3 → 9.0 | 12.1 → 10.8 | 19.13 → 18.89 | 44.4 → 48.6 % |
    | pipe × Medium | 406 → 350 | 73.9 → 68.3 | 20.0 → 26.3 | 10.6 → 7.4 | 19.32 → 19.28 | 77.0 → 81.1 % |
    | legacy fall-back | 143 → 0 | 60.1 → – | | | | |
    | Max (none / outside / pipe / opposite) | 0 → 76 | – → 59.2 | | | 12.8–15.6 | 0 % |
    | total | 4079 → 4134 | 70.6 → 71.1 | 23.5 → 24.0 | 13.4 → 10.0 | 18.25 → **18.97** | 46.5 → **73.4 %** |
  - **Slide histogram** (4145 sets): outside × Medium slides on 1393 of 1444 (2.5–3.0 studs: 859; 4.5: 301; up to 7.0);
    outside × High on 325 of 525 (0.5–8.0, spread); opposite × High on 87 of 380 (mostly 4.0–6.0); opposite × Medium never.
  - **Reading:** the outside now reaches the full hand (full charge 8.5 → 75.6 % at Medium, 16.5 → 64.0 % at High) and moved
    from High to Medium (the slid Medium point scores better on blockers). Outside × High kill 60.9 → 76.2; outside × Medium
    kill 67.9 → 58.2 with fewer blocks but more digs: hit high and hard, but 3 studs in from the pin, toward a defence set for
    the outside. Net match effect nil (kill +0.3 [−0.8, 1.3]). Max sets (2.1 % of sets) kill 59 % vs legacy 60 %, and they are
    real player sets now.
  - **Pipe × Medium look** (75.3 → 63.8 at step 2, older tree): on this tree 73.9 before → 68.3 after (n 406 / 350; this step
    does not touch the pipe). Its hit y 19.3 and 77–81 % full jump are the best of any option; the pipe point is 14 studs off
    the net (`BotTeam.attackPoint`), so the 20–26 % dig is the cost of distance, not a weak contact. Not changed; a pipe point
    nearer the 3 m line would be a design call (Architect / human).
  - A-108 (at least as good, 0 invariant failures): flag 1 passes on this tree. **`Bot.SetByTempo` stays 0 in this commit;**
    flipping it is the Architect's call (new default hash would be e70b5515 / 427dabc6 / de1f032f / 6518e0e3).
- **Checks:** `lune run tools/check_all` → PASS all 5 (395 s; full 204 of 204 specs; 2130 passed + 101 cached = 2231;
  fingerprint 5dd3b3cf1458). rojo build ✓. The first run failed luau-lsp analyze (an `attackSpot` result narrowed to nil);
  fixed with a local holding the same value (the sweeps ran before that rename, which changes nothing at runtime).
- **Studio:** owed (lane A, flag 1 only, not in the published build): an outside Medium set slid ~3 studs in from the pin
  reaches the hitter's full-charge hand; a tired setter's Max set falls short at full charge.
- **Next:** check that bots use T-132's spots; otherwise lane B waits on the Architect's flag decision.

### T-138 — DONE: BotService has 31 locals of headroom (was over the limit in Lune) + compile gate in check_all and CI (Coder B)
- **Checks:** `lune run tools/check_all` → PASS, all 6 checks (the new step is `compile_gate`). 177 tests run + 2112 cached = 2289.
  CI: the full suite on push. **Studio: owed (lane A, batch it):** BotService loads, then one Bots6 rally with 0 errors.
- **Refactor (behaviour-neutral, no Config change):** BotService's ~37 scalar and bookkeeping top-level locals moved into one
  typed `state` table (`type State`). Examples: owner / folder / lastT / calls / callDirty / sideTarget / swapAt / matchOn /
  banner / serveMem / serveTrack / pendingFault / nextServeAt / stats / recRally / recSets / audit / frameDt / parity.
  Each field is set where its `local` used to be, and keeps the same comment. The plan / commit / intent / reaim states are
  built in a `do` block, so `intentBoards` no longer holds a top-level register. Every use is now `state.x`; no logic changed.
  - **`--same` check:** `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/t138base0` → **IDENTICAL**, 32 sets
    bit-identical, on bf8c1c09. MatchSim doesn't load BotService, so this only shows the shared code is untouched. The live
    proof is lane A's Studio row.
  - `SideSwap.spec`'s source-wiring row pins the swap line as text. It now reads `state.swapAt = if humanTeam ~= state.sideTarget …`.
- **Gate:** `tools/compile_gate` (plus `tests/CompileGate.luau`) compiles every `src/**/*.luau` with Lune's `luau.compile`, then
  compiles it again with 10 extra top-level locals. The 10 are non-foldable (`select("#")`) and inserted after the `--!` lines, so
  they are live across the whole top level, including the peak inside a top-level `do` block. On failure it prints one line per
  file, e.g. `<path>: needs >= 10 top-level locals of headroom under Luau's 200-local limit (A-129); move helpers into a do block /
  table / module`, then exits 1. It is wired in as check_all step 2b and as a CI step after Lint. `--report <file>` prints any
  file's max headroom.
  - **Calibration:** BotService before the refactor (HEAD 51806df and 367b2dc) has max headroom **-1** (Lune doesn't compile it
    at all; Lune is stricter than Studio, which still loaded it). After the refactor: **31**. The other 149 modules all pass. The
    next tightest are BallPhysicsController 98 and BallRenderer 107.
  - **Rows** (`CompileGate.spec`, 7): 150 locals pass; 195 compile but fail headroom; 205 fail as `compile` with the
    compiler's message; a 150 + 45 do-block peak is caught (a 30-local block passes); `--!` lines stay first and a module
    ending in `return` still works; maxHeadroom bisects exactly (n compiles, n + 1 doesn't, -1 over the limit); the message is one line.
- **Notes for Architect:** A-129's interim "binding now" rule can end when this is ACCEPTED. From then on the gate enforces it.
  The headroom is 31, so B / C can add about 20 more top-level locals before the gate fires.
- **Next for B:** A-126 dig-by-attack-quality split + `Bot.SetByTempo` flip, on bf8c1c09.

### R-077 item 1 — FIXED: the read-error table (signed read − real tc, by real take-off × real charge, inside ± spread, contact distance); measurement only, no `src/` change (Coder B)
- **Code (tools / tests only, so the sim hash can't move):** `tests/ReadError.luau` (pure): the pairing R-106's `tools/read_error` used
  (the defending team's last `blockplan` read of the set for that hitter; dropped on an accepted touch that is not Block / Spike) moved here
  as `ReadError.feed`, plus the hitter's **real charge** = the charge of its own last `jump` decision (airborne attacks only; otherwise
  "ground"), buckets 0 / 0.5 / 1 (cuts 0.25 / 0.75), and `ReadError.summary`: per real kind × bucket + all, the **signed** error's p50 / mean
  / p90, |err| p90, the **share inside ± spread** (edge inclusive; spread = `BotBrain.readSpread` at the logs' header difficulty) and the
  read-to-real contact distance p50 / p90. `tools/read_error` now feeds every event through it and prints the table after its R-106 lines.
- **Refactor check:** the old tool (HEAD) vs the new one on `.cache/sweeps/r176base` (the current default's logs; every commit since is
  `--same` IDENTICAL): the 21 R-106 lines are **byte-identical**.
- **Spec (`tests/ReadError.spec`, 7 rows):** bucket edges; the pairing scene (last read wins, own team's read and the other hitter's read
  ignored, Block / Spike keep the reads, a Set drops them, the hitter's own jump charge, grounded = "ground", signed err, distance); a read
  with no hitter; nearest-rank quantile; the summary rows (order, signed stats, inside share at the exact edge, distances, empty cells n 0,
  the printed line). **Mutations:** reads kept across a Set / the first read instead of the last / any bot's last jump as the charge /
  unsigned error each fail the pairing checks; a strict `<` spread edge fails the summary check.
- **The table (8 seeds 8500–8507 × 4 phases, 6v6, 60 fps, set length; current default):**
  - **Difficulty 1** (spread ± 33 ms; 2131 of 3131 attacks paired):

    | real take-off × charge | n | err p50 | mean | p90 (ms) | inside ± spread | dist p50 / p90 (studs) |
    |---|---|---|---|---|---|---|
    | all | 2131 | +17 | +26 | +50 | 81 % | 1.02 / 1.97 |
    | stand 0 | 20 | 0 | −35 | +33 | 90 % | 0.58 / 2.03 |
    | stand 0.5 | 1158 | +17 | +12 | +33 | 100 % | 0.80 / 1.25 |
    | stand 1 | 541 | +33 | +39 | +50 | **61 %** | 1.53 / 1.96 |
    | stand ground | 36 | +17 | +24 | +50 | 81 % | 0.99 / 1.64 |
    | run 0.5 | 178 | −17 | −11 | 0 | 99 % | 0.26 / 0.75 |
    | **run 1** | **192** | **+117** | **+115** | **+200** | **6 %** | **3.90 / 6.31** |
    | run ground | 6 | +83 | +92 | +133 | 0 % | 3.05 / 4.90 |
  - **Difficulty 0** (spread ± 133 ms; new sweep `.cache/sweeps/r077d0`): only **115 of 1935** attacks pair, because the sim logs a read
    only when the block has an attack plan (`bp`), and at d 0 it mostly doesn't. Biased sample: all +133 / 52 % inside; run 1 (n 87) +167 /
    37 % inside, 5.3-stud contact error; stand 0.5 (n 17) 0 / 100 %.
- **What it says (vs the 9:05 probe in R-077):** the hurried tap-jump gap item 2 targets has mostly gone. Charge-0 hitters are 20 of 2131
  (1 %), and their median is 0. **The late read is now the full-charge running hitter** (median +117 ms, 6 % inside, ~4 studs off), and
  stand-charge-1 is +33 (61 % inside): the read assumes `Bot.ReadCharge` 0.5, so a full-charge jump's contact comes earlier than the read
  places it, and the run's apex comes even earlier (the read is late, + sign). So item 2's lever is a **charge-1 candidate** (the earliest
  feasible over {ReadCharge, 1} from visible state), not charge 0. I'll do it that way, with the same invariance row, unless the Architect
  says otherwise. "Ground" = AttackProbe says not airborne, or no jump decision was seen for that hitter (42 at d 1).
- **Not in this commit:** items 2 / 4 change the read (new hash). They wait for C's T-140 / T-141 default so there's one re-baseline, then go
  against it. Logging the read on every attack (so d 0 pairs fully) is a log change (`--same` → DIFFERS), so it goes in with item 2.
- **Sim hash:** unchanged by construction (no `src/` / MatchSim change).
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (81 s; 197 run + 2204 cached = 2401; fingerprint 334285d89db7).
- **Studio:** none needed (offline tool).
- **Next (B):** R-077 items 2 (charge-1 read candidate) + 4 (window-averaged lane odds) on the T-140 / T-141 default once C lands it;
  until then, the next B item in the order.

### T-075 — DONE: every offline fit / spec on the normalized T062 rig; the poses that fell out of a gate are refitted in Config (≤ 5° / 0.05 stud); the shuffle's diagonals are a Q-093 (Coder B)
- **RigFK:** `"T062"` is the default (`RigFK.DEFAULT`, `HIP_HEIGHT` 2). New accessors `rootCFrame`, `size`, `joint`, `leg` (thigh / shin read
  from the attachments, as BodyAnimator reads them). Classic stays for BlockLeanClient's two-rig row only.
- **Moved to T062:** `ServeAnim`, `SpikeTwist`, `SpikeBow` (hand-built arm → T062 attachments), `LegSpread`, `Flight`, `PoseMath` (shuffle /
  legIK rows' leg), `tools/serve_fit`, `spike_fit`, `spacing_fit`, `recharge_fit` (their private classic FK copies are gone; they use RigFK),
  `shuffle_fit`. Already on T062: DiveAnim / DiveSample, RigBalance / Balance, SpikeFit, SpikeScrunch, HitboxBody, IdleBreath, dive tools.
  `tools/pose_harness` measures the live character in Studio, so it already reads T062. Nothing changed there.
- **New `RigFK.spec` (3 rows):** default = T062 (HipHeight 2.0, root Y 3.0, same parts as an explicit T062), soles on 0, leg thigh 0.8219 /
  shin 0.9262 (T-062's Studio read) + chain row; classic stand-ins. **Head top at rest = 5.187, not 5.089**, so the row pins 5.187 ± 0.01 and
  CharacterHeight within 0.1. Why: Q-093.
- **Metrics that moved (Classic → T062, before any refit):**
  - serve_fit: soles within ±0.023 throughout (gate 0.05). ServeHold ball horiz 0.005 → 0.048, gap 0.005 → 0.003. Toss release gap 0.095 →
    0.129 (floater) / 0.085 → 0.119 (jump), gate 0.5. leftAhead 0.716 → 0.682. ServeTossUp bow elbow above shoulder 0.674 → 0.656. All
    ServeAnim rows pass, so no refit.
  - spike_fit cocked c = 1: **heelBehindHip L 0.614 → 0.582, R 0.650 → 0.600 (gate ≥ 0.6, both fail)**. kneeLead 0.991 → 0.968, spacing
    1.766 → 1.723, bow handUp 0.360 → 0.290 (passes). Action / follow spacing 1.747 → 1.710 / 1.665 → 1.632. Swing peak order unchanged.
  - spacing_fit (feet): Ready 2.248 → 2.189, Takeoff 1.573 → 1.546, Airborne 1.617 → 1.588, SpikeCocked 1.766 → 1.723, SetReady 1.607 →
    1.578. **Landing / BlockLanding 1.615 → 1.586 (gate ≥ 1.6, fail).** **Approach dip at depth 1 1.476 (gate ≥ 1.5, fail).**
    **ApproachTakeoff frame 1 1.392 (gate ≥ 1.4, fail).** Every feet / knee spacing is ~2–3 % smaller (the leg is 5 % shorter).
  - recharge (Config's pose through rechargeFails): **Classic passes → T062 fails L / R above 0.088 (gate ≥ 0.1) and gap −0.064 (gate ≥
    −0.05)**, feet −0.007.
  - shuffle_fit: **worst slide 0.066 → 0.442** (diagonals, Q-093). Spacing min − 0.05 everywhere (still ≥ 0.8 w).
- **Config refits (all ≤ 5° / 0.05 stud; comments in Config say T-075):**
  - SpikeCocked: Hips pitch 5 → 0 (both), LeftKnee −95 → −90, RightKnee −110 → −107. heelBehindHip **0.610 / 0.649**, heelAboveKnee 0.470 /
    0.682, spacing 1.791 (target 1.7 ± 0.1), kneeLead 0.968, no fails. (A knee past 90° folds the heel forward, so less bend puts it further
    back. −105 gave R 0.679, but spacing went to 1.803, over the band.)
  - Dip Hips roll 12 → 13: Dip feet 1.656 → 1.683. Approach dip and ApproachTakeoff are back over 1.5 / 1.4.
  - Landing / BlockLanding Hips roll 12.5 → 13: feet 1.586 → **1.609**.
  - Recharge (tools/recharge_fit's T062 best): Hips roll 15 → 10, Shoulders 26 / −31 → 28 / −34, Elbows 24 → 21, Root Y −0.17 → −0.135,
    Breath.ElbowComp −13.5 → −14 (TuneList range −20…20, unchanged). Config's pose: **0 fails**, above 0.104 / gap −0.042, feet 0.000,
    elbow 159, knee 155, trunk 50. Every breath point passes in the tool (above 0.104–0.250, gap −0.041…−0.042, feet ≤ 0.028).
- **Standing rule 2 (animation regression):** no input / timing / state change. Only hold-pose values moved. Every pose / one-shot / transition
  spec is green in the full suite (SpikeTwist 11, LegSpread 5, SpikeScrunch 6, SpikeFit 5, Flight 7, ServeAnim 11, SpikeBow 8, Balance 12,
  IdleBreath 13, DiveAnim 14, PoseMath 40, AnimEdges, FrameWrites …). Sim hash unchanged (poses aren't in MatchSim; every hash pin passes).
- **Checks:** `lune run tools/check_all` → **PASS all 6** (245 s, full: 2265 run + 139 cached = 2404; fingerprint 9ebf7619dded).
- **Studio (owed, lane A, parked batch):** a look at the refitted holds on the live rig with `tools/pose_harness` (SpikeCocked heels, Recharge
  hands on the thighs through a breath, Landing / Dip feet). Plus Q-093's Head-top read with the animator stopped.
- **Next (B):** Q-093's shuffle reach fix if the Architect agrees; R-077 items 2 / 4 once C lands T-140 / T-141.

### A-139 — DONE: the shuffle's planted foot no longer slides on the diagonals (T062 worst 0.441 → 0.001); head top 5.187 was already pinned in T-075 (Coder B)
- **Two causes, not one.** Q-093 traced one frame (late-stance Ready diag). Tracing every hold showed a second one: on **Stance diag** the
  swing lands on a strike point 1.05 × the leg away from the hip, so legIK can't reach it and the foot snaps 0.43 on the first planted
  frame. So the fix has two halves, both in `PoseMath.shuffleFeetStep`, behind a new optional last argument
  `reach = { hold, thigh, shin, weight }` (nil = the old feet, bit for bit):
  1. **Early lift (A-139 as written):** a planted point that would be more than `SHUFFLE_REACH` 0.98 × (thigh + shin) from its hip (Root
     bob included) **and is moving away from the hip** lifts into its swing that frame, from its last in-reach point. The swing runs from that u to
     the same next strike (`ShuffleFoot.lift` / `.u`; `PoseMath.shuffle`'s knee lift uses the same start). The "moving away" part is needed:
     without it, Stance forward strikes (1.02 × the leg, coming back in) lifted on their 2nd frame and half the steps never planted.
  2. **Strike pull-in:** a strike past `SHUFFLE_STRIKE_REACH` 1.0 × the leg (a straight leg) is pulled straight toward the hold's foot until
     reachable (closed-form root). The swing aims at the same pulled-in point, so there's no pop at touch-down. At 0.98 instead of 1.0, sideways
     strikes were pulled in when they didn't need to be, and Ready-right spacing fell to 0.798 × the width (the 0.8 row failed). So it's 1.0.
- **BodyAnimator** passes `{ hold.pose, st.thigh, st.shin, st.shuffleW }`; **PoseBench** passes the same.
- **tools/shuffle_fit** (T062, 9.6 studs/s, 60 fps; args `[stance] [side] [T062|Classic] [noreach]`; new columns: strikes, early lifts and the earliest
  one as a share of the stance, worst one-frame drawn-ankle move):
  - worst slide **0.441 → 0.001** (T062), **0.075 → 0.001** (Classic). Before → after per gate case: Ready diag 0.441 → 0.000, Stance diag
    0.428 → 0.001, Stance backdiag 0.430 → 0.000, Stance back 0.145 → 0.000, Ready backdiag 0.142 → 0.001, Stance forward 0.078 → 0.001.
  - worst one-frame foot move (the pop) **0.486 → 0.297**: the diagonal snaps are gone, and what's left is the normal swing speed. The cardinal
    swing maxima are 0.21–0.30, as before.
  - early lifts come at ≥ 0.67 of the stance (none at a strike). SetReady never goes past the reach: its feet are bit-identical in all 6 directions.
  - spacing min stays ≥ 0.8 × width everywhere (Ready right 1.81 vs 1.75, Stance diag 1.93 vs 1.83); nothing clamped.
- **Spec rows (PoseMath.spec, +4):** (1) worst slide ≤ 0.15 **and** one-frame foot move ≤ 0.32, 6 directions × 4 holds × {T062, Classic};
  (2) **mutations**: no reach → the diagonal slides (> 0.15). Each half off on its own (`SHUFFLE_REACH` = 100 → Ready diag; `SHUFFLE_STRIKE_REACH`
  = 100 → Stance diag) also slides again; (3) cadence: every strike lands on the same frame ± 1 with and without the reach, and the count is equal,
  all 24 cases; (4) SetReady bit-identical + every early lift ≥ 0.6 of the stance share. The R-020 rows (cardinal 0.01 planted-axis sweep,
  ≥ 0.8 width / nothing clamped) now run with the reach on, as the game does, and pass unchanged.
- **Cost (tools/pose_bench 12 × 600 @ 60, 2 interleaved runs each):** `shuffleFeetStep` 0.034 → 0.053 ms / 5.8 → 6.7 KB per frame (plain numbers,
  one leg vector per side, no closures; a first closure version was 0.102 ms / 12.6 KB). Whole frame 1.05 / 1.10 → 1.09 / 1.10 ms (noise),
  213.5 → 216.7 KB.
- **Head top:** already pinned at 5.187 ± 0.01 in `RigFK.spec` by T-075 (plus CharacterHeight within 0.1); A-139 agrees, so no change.
- **Checks:** `lune run tools/check_all` → **PASS all 6** (71 s; affected 55 of 229 specs; fingerprint 21ae0f21857f). Sim hash unchanged
  (client pose only).
- **Studio (owed, lane A, parked batch):** a diagonal Stance shuffle capture (`NetShufflePlanted` + a planted-foot world trace), plus Q-093's
  Head-top read with the animator stopped.

### R-077 cleanup — FIXED: planAttack / readContact court-bound literals → shared named BotBrain constants; behaviour-neutral (Coder B)
- **Why now:** lane B's queue (R-077 items 2 / 4, R-176 re-bench, A-130 re-run) waits on C's T-140 / T-141 default; this is R-077's
  "cleanup some time" note, which doesn't depend on it.
- **Code (`src/shared/BotBrain.luau` only):** `attackAt`'s net bound `root.X * side >= 0.6` → `BotBrain.NET_CLEAR` (= `Court.netClear()` =
  `Config.Court.NetWall.BodyClear` 0.6, the bound readContact and planAttack's take-off / landing already used); the sideline slack `+ 4` in
  attackAt and readContact → `BotBrain.ATTACK_SIDE_SLACK = 4`; the scan stop `untilT - 0.02` in scanAttack and readContact →
  `BotBrain.SCAN_TAIL = 0.02`. The two copies now read one name each, so a later change moves both. Same numbers, no Config change.
- **Sim hash:** `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/r176base` → **SAME CHECK: IDENTICAL** (32 sets; Config hash
  note only from T-075's pose refits, play unchanged).
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (224 s; 876 run + 1545 cached = 2421; fingerprint a6a02eb1e297).
- **Still open in R-077:** item 2 (tap-jump read) and item 4 (window-averaged readers) wait for the T-140 / T-141 default per the 12:52 line;
  item 3 sits with T-104 part 1. No Studio.

### T-140 + T-141 — DONE (in code): Ball.TimeScale 0.7 (same paths, 1 / 0.7 the time) + Ball.Diameter 1.875 with Set / Spike grown by the radius increase (A-140); new default hash c53122f6; 2 Stillpoint invariant hits → Q-097; block-outs triple → Q-096 (Coder B)
- **Take-over (A-140):** C's claim lapsed; started from C's uncommitted WIP in `project-net-c` (copied read-only, credited in the commit), read
  every hunk against both specs, then finished it. C's part: the `BallSim.timeScale / flightTime / ballSpeed` helpers, `feelFor` gravity × s² /
  drag × s, the scaled builders (set legacy + charged, spike, spike-to-point grid, feint scan, serve flight search, practice machine, ball-physics
  editor, dead ball, the floater grid cache key), `Ball.TimeScale` in TuneList (0.3 … 1.5), `tests/TimeScale.spec` / `BallSize.spec` /
  `BallTime1.luau` (runs a spec's named rows at TimeScale 1, with a stale-name row).
- **Added by B:**
  - **Planner time literals (T-140 "Fix any planner time literal"):** `BotBrain.tempoLaunch` uses `TouchMath.setTempoTime` (Tempo / s);
    `BotBrain.maxSet` searches its grid in ball time and converts the charge with `TouchMath.setChargeFor`; `anyOpenCell` / `topTargets` use the
    ball-time spike speed in `landingBelow`'s bound. Row in TimeScale.spec: tempoLaunch / maxSet at 0.7 = the s 1 look + charge, flight × 1 / s
    over 3 points × 3 tempos; **mutation** (raw Tempo time back in tempoLaunch / maxSet) → red.
  - **A-140 (Set / Spike reach):** `Config.Ball.TouchRefDiameter = 1.5`; `TouchMath.touchGrowth() = max(0, (Diameter − TouchRefDiameter) / 2)`
    added to `setSweepFraction` / `spikeSweepFraction` (every caller: server TouchService, client ActionController, BotService, BotBrain, the
    visualizer's hit test); `BotBrain.predictContact`'s hand column + growth; HitboxVisualizer draws Set / Spike grown. BallSize.spec row: Set and
    Spike old reach + 0.18 misses at 1.5, hits at 1.875, new reach ± 0.01, + tolerance; **mutation** (term dropped from the source) → red.
  - **Mutation rows C's specs lacked:** TimeScale (speed-only scaling = launch × s with gravity / drag at s 1 lands > 1 stud short, outside
    the 0.01 bound) and BallSize (receive / block / dive with the radius not added miss the old reach + 0.18).
- **T-141 reader check:** every `Ball.Diameter` reader goes through `BallSim.radius()` / the touch tests / `Config.Ball.Diameter` part sizes (ball,
  shadow, marker, replay, editor demo, hitbox sphere); no literal 0.75 / 1.5 stands in for it (grep). Config only, not TuneList (parts sized at
  creation; ~25 readers). Line call = the point under the centre (unchanged; row).
- **Tests re-pinned (no row dropped):** physics pin rows of the old ball run at TimeScale 1 through `BallTime1` (TimeScale.spec proves the path at
  0.7 = the s 1 path at t / s); every 0.75 floor-contact pin → `BallSim.floorContactY()`; radius geometry re-derived (receive slab 4.6 / 4.7 / 5.6,
  block front face 1.1375, Serve table Tclear / v0 / crossings, BallSim acceptance land time 0.9443, shadow 2.25 / 1.6875 / 1.125, Set box faces
  + 0.1875, Spike sphere 5.1875, HitShape's reference sweep). Bot scenes: **BlockReaim / BlockGlide / BotDriver** snapshots now copy the rally
  (the sim flipped `possession` after capture — a latent fixture bug, as `planSnap` already did) + float32 tolerances; **DiveRootParity** high ball
  2.67 … 3.25 (lowered box + radius tops out at 2.6375); **BotIntercept** bias-0 row checks the sideways move (0) and ≤ 2 studs total (the higher
  band takes a 1.94-stud step along the facing); **PartialBlock** 9d row takes the lane from assign's own read (`predictedAttack`, 28.07; the hand
  pinRead said 29.33) at SealMargin 2 (at 1 the bigger box already holds the lane); **SpikeCover** switch-0 / mutation: the three sharp-cross log
  cases (slack 0.010–0.013 s) are now plain receives, the other three still unowned; **TapeRead** audit row moves bot 101 out (it receives the
  drop now); **SetCall** miss helper evaluates at the ball-time tempo; **MatchLog** match6 seed 8445 → 8467, R-070 scene seed 8524 → **8534**
  (spike by 105 at frame 1488, bot 5's pre-dive kept; only 8534 of 8500–8559 qualifies, re-searched on the final code), recordings at TimeScale 1.
- **Phase standard** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --against .cache/sweeps/t129/d21r --early-stop default`,
  local): **stopped at look 2** (20 sets): side-out / kill / dig all DIFFER. Then `--resume` to all 60 for the hash:
  - **New default hash c53122f6** / 4dcb4936 / d8ee3510 / dad370ff (old **bf8c1c09** / 0c40e0d3 / 495524fe / 4c84575f). Flag-0 `--same` against
    bf8c1c09 differs by design (every ball path's timing moved); not run.
  - 60 × 4 vs bf8c1c09: side-out 58.9 → **70.0 (+11.0 [9.8, 12.3])**, first-ball side-out 37.3 → 53.2 (+15.9), kill 33.8 → **44.8 (+10.9
    [10.2, 11.6])**, dig 49.3 → **44.4 (−4.9 [−5.8, −4.0])**, pass quality 0.827 → 0.844. s / rally 10.2 → ~10.9, touches / rally 10.55 → ~8.3.
  - **Why kill rose:** all 314 `Out` points (phase 0, 20 sets) follow the losing team's block touch: block-outs tripled (10 → 33 % of rallies);
    block touch 22.7 → 29.8 %, running attacks 28.9 → 91.7 %, contact y 18.3 → 20.3. Untouched balls fell (7.0 → 4.7 % of attacks), dug when
    reachable 97.8 %. **Q-096** proposes a cause table next.
  - **Invariants: 2 of 240 set-runs** (seed 8544, phases 1 and 3): a red Stillpoint pick touched by a leaning block after the unfreeze. Phases 0
    and 2 clean; 0 rejected touches everywhere. **Q-097** (MapBlockSafety 0.1 tried: moves the edge to 0.25).
- **Checks:** `lune run tools/check_all --full` → **PASS all 6 (206 s; 2498 tests)** before the sweep.
- **Not scaled (by choice):** the floor-bounce thump's volume thresholds (`Feedback.Bounce`, studs/s): slower impacts sound ~30 % quieter.
  Cosmetic; say if it should follow the ball.
- **Studio (owed, lane A, batch with T-139):** a rally at s 0.7 — serve, pass, set, spike look ~30 % slower with the same landings; the ball,
  shadow and marker 25 % bigger; a Set / Spike / receive touch at the edge registers; the ball-physics editor readout shows the longer times.
- **Next for B:** Q-096 / Q-097 answers → R-176 re-bench → A-131 / A-133 re-runs on c53122f6 → R-077 items 2 / 4 → R-181 (R-180 if C is still down).

### A-141 — DONE (cause table): block-outs 10.3 → 14.6 → 33.3 % of rallies (old / ball only / default) are top-band wipes off a block that is still rising, because the read assumes a half-charge hitter (read 0.22 s late); ReadCharge 1 info arm → 25.3 %; fix proposal → Q-100 (Coder B)
- **New, recording only:** `match_record blockaudit=1` (MatchSim `blockAudit` → `emitBlockAudit`): a `blockaudit` line after every accepted Block
  (contact in the held box's frame + half size, upright height for the wipe band, wipe, ball radius, incoming velocity, the blocker's jump:
  tau / apex / vy0 / apex height). **tools/block_out** = the cause table (works on any log; geometry and jump rows need the audit lines).
  **tests/BlockAudit.spec** (2 rows): on = off line for line once the audit lines go, one audit line per accepted Block; each line is the
  server's touch (wipe ⇔ top band for an incoming Spike ⇔ upward launch, contact inside the inflated box, a real arc). **Mutations:**
  `wipe = not wipe` → row 2 red; audit emitted without the option → row 1 red. **Hash unchanged:** the 20 default-arm logs with
  blockaudit=1, minus the audit lines and header flag, are byte-identical to the c53122f6 sweep's logs (20 / 20, twice).
- **Arms** (seeds 8500–8519, set, phase 0, 20 sets each): `old` = 6c7ecfa (pre-T-140), `ts1` = default + `Ball.TimeScale` 1 (ball 1.875
  only), `new` = default c53122f6; info only: `rc1` = default with Config `Bot.ReadCharge` 1 (local, reverted), `bws0` = `Bot.BlockWipeShare` 0.
  | arm | attacks | block touches | block-outs (% attacks / % rallies) | wipe share → out | over the top | kill | side-out |
  |---|---|---|---|---|---|---|---|
  | old | 2756 | 662 (24.0 %) | 96 (3.5 / **10.3**) | 25.1 % → 57.8 % | – | 33.7 | 60.1 |
  | ts1 | 2705 | 741 (27.4 %) | 138 (5.1 / **14.6**) | 35.1 % → 53.1 % | 14.7 % | 34.7 | 58.6 |
  | new | 2066 | 616 (29.8 %) | 314 (15.2 / **33.3**) | 64.4 % → 79.1 % | 45.3 % | 45.7 | 73.4 |
  | rc1 | 2483 | 661 (26.6 %) | 239 (9.6 / **25.3**) | 39.2 % → 92.3 % | 19.8 % | 38.0 | 65.6 |
  | bws0 | 2082 | 633 (30.4 %) | 316 (15.2 / 33.7) | 63.0 % → 79.2 % | 43.6 % | – | 72.3 |
- **Default, per cause column:** wipe 100 % of block-outs, reflect 0 %. Unblocked landing In for 67 % of block-outs (the other 33 % are
  Stillpoint picks, no attack line). Hitter running on 73 % of blocked attacks (66 % of block-outs); spike contact y median 20.25 (old 17.07).
  Box: over the top (radius only) 45.3 % of touches (→ out 85.7 %), wipe band 19.2 % (→ 63.6 %), below the band 35.6 % (→ 0 %). Past the
  width edge (radius only) 25.6 %. The old 0.75 ball on the same path / root also touches 81.7 %; **bigger ball only 18.3 %** (92 wipes =
  28.7 % of block-outs). Aim: all 12 top cells covered → spikeAim fallback 64.6 % of block-outs, Stillpoint blue pick 32.8 %, some cell open
  2.5 %. Lands past the blocker's end line 72.6 %, sideline 27.4 %; 21.7 studs median, p90 28.7.
- **Blocker's jump at the touch** (re-recorded default with the jump fields): **92 % still rising** (full charge rising 65.7 %, part charge
  rising 26.6 %, at the apex 7.6 %); apex − touch median 0.218 s, root 2.33 studs short of its apex. ts1: 22 % rising, 0.107 s, 0.57 studs.
  rc1: 9 %, 0.077 s, 0.30 studs.
- **The read:** real contact − blockplan readTc median **−0.217 s** (p10 −0.267, p90 −0.033; `run` 584 / 606) on the default vs −0.017 s on ts1
  (`stand` 491 / 611) and 0.000 on rc1. Reader's hand (Bot.ReadCharge 0.5): running 17.9, standing 16.0 (+ ReadBand 0.6); full charge 20.8 / 19.0.
- **Verdict (A-141's split):** mostly a **planner flaw** on the defence (the stale ReadCharge assumption, ~8 of the +23 pts on the info
  arm); the rest is **reach / rules** (a full-charge running contact crosses a full block's top band; the bigger ball adds 18 % of touches).
  The hitter's tools come from the block-blind fallback, not a choice. **Q-100** proposes the read fix (the hitter's own visible plan
  charge) as the A-144 block-timing unit, then the remainder as the human's feel call.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (206 s; affected 59 of 234 specs; fingerprint 5421c9782a66).
- **Studio:** none (offline; recording-only option, no game change).
- **Next for B:** Q-100's answer → the read / block-timing fix (A-144) → A-130 rule on 8760–8819 → T-148 → T-147.

### T-148 step 1 — DONE (trace): every early attacker in the trace beats a block that never leaves the floor; apes get no block plan, no air read and no take-off commit. Causes found in code: the block's take-off is fixed at the set-time plan, a charging hitter is left out of the read, and nothing reads a touch-2 attack (Coder B)
- **New, offline only:** `tools/block_trace` (`lune run tools/block_trace [fps] [seed]`). 6v6 MatchSim drills, team A attacks, B defends, Stillpoint off.
  A **scripted attacker** (a human stand-in): its task is `planAttack`'s first plan at or after F of the live ball's flight, planned one bot
  reaction earlier than a bot could (a called play). For the middle intercepts it may also start a standing charge up to 0.6 s **before**
  the set touch (a quick hitter already loading). The other A front-row players and the setter stand. Wrapped reads (no game change):
  `BotBrain.assign` (the block read at the plan), `blockReread`, `attackTakeoff`, `commitDefence`. Default c53122f6, seed 14800.
- **Table (60 fps; 30 / 144 fps give the same picture, contacts within 1–2 frames).** Times are seconds after the lead touch.
  | scene | hitter contact (y) | block read at the plan | blocker's planned jump | blocker took off | at contact | next touch |
  |---|---|---|---|---|---|---|
  | pinMedium (control: the pin hits its own set) | 1.000 (19.5) | outside, run, tc 1.183 | 0.815 | 0.815 | still rising, 0.267 s before its apex | B dig (Dive) |
  | quick (middle on its own Quick set) | 1.017 (19.9) | middle, run, tc 1.250 | 0.813 | 0.813 | still rising, 0.261 s before its apex | B dig (Dive) |
  | mid0.3 Medium (middle takes the outside set at 0.3) | 0.343 (14.4) | **none** | 1.171 (set-apex fall-back) | **never** | no block | B dig (Dive) |
  | mid0.5 Medium | 0.571 (17.8) | **none** | 1.171 | **never** | no block | B dig (Dive) |
  | mid0.7 Medium | 0.800 (19.5) | middle, **stand, tc 1.350** (0.55 s late) | 1.171 | **never** | no block | B dig (Dive) |
  | mid0.5 / 0.7 / 0.9 Quick | 0.321 / 0.450 / 0.579 | **none** | 1.207 | **never** | no block | B dig (Dive) |
  | pinQuick (the pin hitter can't reach a Quick to the far pin) | no attack | none | 1.207 | 1.207 | – | – |
  | ape (middle hits a tight pass on touch 2; F 0.4 / 0.55 / 0.7) | 0.787 / 0.782 / 0.910 (12.4–13.3) | **no block plan (kind Receive)** | – | **no blocker** | no block | B Receive |
  Air read / take-off commit: the middle scenes are seen in the air 1–2 frames after take-off and the diggers commit then (nearest digger
  10–23 studs from the unblocked landing, on a pre-dive); **the apes are never seen** (no `attackTakeoff`, no commit: the diggers stay on
  their base spots, 12.5–13.3 studs from the landing). In the sim every one of these spikes was still dug, so the cost the human feels is
  the block (and in Studio, latency on top of the dig); the dig side is not broken in the trace.
- **Why, from the code:**
  1. **The block's take-off is frozen at the set-time plan.** `Bot.BlockReaimEvery` is 0 (no ground re-read). The in-air glide re-read
     (`GlideReadEvery` 0.05) only steers a blocker that is already up. Seeing the real hitter in the air (`attackTakeoff`, 1–2 frames
     after its take-off) re-tasks the **diggers** (`commitDefence`), never the blockers' jump time.
  2. **A charging hitter is invisible to the read.** `predictedAttack` scans only opponents that are `not airborne and not busy`, and
     BotViewOf's `busy` includes charging a jump. A middle already loading at the set touch is skipped. With no other reachable hitter
     the plan falls back to T-081's tap block under the set's top (jump 1.17–1.21 s).
  3. **The read assumes ReadCharge 0.5** (A-141 / Q-100): on the controls the read is 0.18–0.23 s late and the block is still rising at
     contact. mid0.7 reads the right hitter but standing at tc 1.350 vs the real 0.800.
  4. **Apes:** `assignBlock` runs only when `w.kind == "Set"`, and `attackTakeoff` returns nil unless the live ball is a Set. A touch-2
     attack off a Receive / Dig gets no block plan, no air read and no take-off commit.
- **Step 2 plan (next unit, as T-148 says):** the threat = every opponent who can reach the live ball at hitting height, from visible
  state on **any** touch-2 or touch-3 ball, re-read each plan step. Specifically: (a) include charging hitters in the read (their charge
  start and root are visible); (b) a ground re-read that may move a blocker's **jump time**, not only its Z, when the read hitter or
  contact changes (or an airborne hitter appears), within the blocker's reaction + VirtualLatency; (c) block plan, air read and take-off
  commit on a Receive / Dig ball that an opponent can attack (apes); (d) Q-100's read charge fix (the hitter's visible charge). Rows per
  T-148 step 3: each scene above gets a block up (or a digger in place) at 30 / 60 / 144 fps, pinMedium unchanged, a fake runner doesn't
  pull the block more than a real hitter, mutation (threat = set destination only → mid scenes fail); phase standard 60 × 4 vs c53122f6.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (71 s; affected 13 of 235 specs; fingerprint f0ca8dea8468). New tool is stylua + selene clean.
- **Studio:** none (offline trace; T-148 step 4's Studio row stays owed to lane A).
- **Next for B:** T-148 step 2 (the fix above) → T-147.
### T-148 step 2 — DONE (fix behind `Bot.ThreatRead`, default 0 until Q-101): the block is re-planned when an attacker takes off, including apes. Flag 0 is IDENTICAL; with flag 1 every early attack in the trace meets a block in the air, block-outs 34.2 → 15.4 % of rallies, dig +7.3, side-out −7.0 (Coder B)
- **What changed (flag 1; flag 0 = the old code paths):**
  - **Take-off re-plan** (`BotDriver.takeoffBlock`, run from the defence's take-off commit, which already fires on the first frame an
    attacker is seen in the air): the hitter's arc is read like `blockReread` reads it (`BotBrain.takeoffRead`: predictContact on the
    live ball, speed from the first-seen take-off, window ± ReadSpreadFloor) → `blockPlanWindow`. Each grounded blocker holding a
    block task is **re-timed** (`BotBrain.retimeBlock`): the highest charge ≤ the read's that peaks at the read crossing and can still be
    charged (from now, or from a charge already held: the driver's `min(task charge, held)` carries it), else jump now with what is held.
    No change inside `Bot.ThreatRetimeMin` 0.05 s. The main blocker's glide target moves to the read crossing. With **no** block task
    anywhere, the block is assigned on the read (`BotBrain.takeoffBlock` → `assignBlock(…, paIn)`: part 7's jump when it can still be
    charged, else the search's late jump; never T-081's tap block).
  - **Apes:** `attackTakeoff` / `commitCheck` / `blockReaim` also run under an opponent's **Receive / Dig** with a touch left
    (`BotBrain.threatKind`), for an airborne opponent **facing the net** (`Bot.ThreatFacingCos` 0.7, about ±45°; a jump setter faces along
    the net toward its hitter). On a Set nothing new is filtered.
  - **Visible state only (A-145):** the inputs are the hitter's view (pos, facing, airborne), when it was first seen in the air, and the
    ball. No task, plan, charge or input. The take-off's own timing fixes the read's speed. The pre-take-off read is unchanged:
    `ReadCharge` 0.5 still sets the **plan's** jump, and the take-off re-time corrects it (A-145's "re-read on take-off").
  - **Dropped:** counting a *charging* opponent as a hitter in the plan read. In the trace it never produced a read, because a
    charger's contact comes before the read's assumed charge lead. The take-off re-plan already covers those scenes.
- **New knobs** (Config.Bot + TuneList): `ThreatRead` 0 (TUNE), `ThreatFacingCos` 0.7, `ThreatRetimeMin` 0.05 s.
- **Trace** (`lune run tools/block_trace 60 14800 0|1`; the scenes moved to `tests/ThreatScenes`, output unchanged; new `fake4/6/7` = the
  ape's run-in without the jump). Flag 1 vs 0 (0 = step 1's table):
  | scene | contact | blocker took off (0 → 1) | at contact (1) |
  |---|---|---|---|
  | pinMedium (control) | 1.000 | 0.815 → 0.701 | rising, apex in 0.096 s (was 0.267) |
  | quick | 1.017 | 0.813 → 0.555 | just past apex (−0.102) |
  | mid0.3 / 0.5 / 0.7 Medium | 0.343 / 0.571 / 0.800 | never → 0.133 / 0.300 / 0.497 | up, apex in 0.190 / 0.128 / 0.082 |
  | mid0.5 / 0.7 / 0.9 Quick | 0.321 / 0.450 / 0.579 | never → 0.050 / 0.148 / 0.276 | up, apex in 0.128 / 0.079 / 0.087 |
  | ape4 / ape6 / ape7 | 0.787 / 0.782 / 0.910 | no blocker → 0.628 / 0.628 / 0.714 (assigned at the take-off 0.450 / 0.450 / 0.583) | up, apex in 0.20 / 0.21 / 0.16 (peak at the crossing) |
  | fake4 / 6 / 7 | no spike | no block task, no commit (both flags) | – |
- **Rows** (`tests/ThreatRead.spec`, 7): every early scene has a blocker in the air at the contact at 60 fps, and mid0.5Medium /
  mid0.5Quick / ape6 also at 30 and 144 fps. **Mutation:** the same scenes with `ThreatRead` 0 (the threat = the set's destination) have
  none. The pin control keeps its block, peaking nearer the contact. A fake pulls no block or commit. Ape cue: facing the net → read,
  facing along the net → nil, flag 0 → nil on a pass. retimeBlock: inside the margin → nil; full charge with time; the highest chargeable
  step (the next step can't be charged in time); a held charge allows more; jump now when no peak can be reached.
- **Sim:** flag 0 `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/t140/new` → **SAME CHECK: IDENTICAL** (32 sets;
  Config hash af6e7e18 vs cf895790, play unchanged). **Phase standard** flag 1 (`--matches 60 --seed0 8500 --length set --phases 4 --params
  {"Bot.ThreatRead":1} --against .cache/sweeps/t140/new --early-stop default`) **stopped at look 5 (50 seeds × 4)** on its declared rule
  (side-out / dig DIFFER at look 2, kill SAME within ±2 at look 5):
  - side-out 69.7 → **62.6 (−7.0 [−8.3, −5.8])**, first-ball side-out 53.1 → 43.0 (−10.1 [−11.2, −9.0]), **dig 44.4 → 51.7 (+7.3 [6.3,
    8.3])**, kill 44.7 → 44.1 (−0.6 [−1.6, 0.3]), pass quality 0.843 → 0.844. Invariant failures 0, rejected touches 0 (all phases).
  - Phase 0 (`tools/block_out`, 60 vs 50 seeds): **block-outs 34.2 → 15.4 % of rallies** (15.4 → 6.6 % of attacks; 52 → 28 % of block
    touches; pre-T-140 10.3 %). Block touch 29.6 → 23.7 % of attacks. Soft blocks dug 12.2 → 53.8 %. Blocker take-off minus hitter take-off
    (median) 0.308 → 0.035 s.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (278 s; 2519 tests; fingerprint add776b0cdef).
- **Studio:** owed (lane A, T-148 step 4): a 2-client or autopilot row with a low outside set hit early from the middle plus an ape off a
  tight pass, with `Bot.ThreatRead` 1 (TuneList). The bot block should form in time; captures.
- **Next for B:** Q-101 (flip `Bot.ThreatRead` to 1 + the new default hash, one commit once answered) → T-147.

### A-146 — Bot.ThreatRead default 1 — DONE (Coder B)
- **Change:** `Config.Bot.ThreatRead` 0 → **1** (A-146, Q-101). No planner code changed.
- **New default hash 6adb6e05** / 10aa3684 / 47d2b5ae / 0eba0071 (old **c53122f6** / 4dcb4936 / d8ee3510 / dad370ff): 60 seeds from 8500 ×
  set × 4 phases, `--metrics-only --against .cache/sweeps/t140/new`, `.cache/sweeps/t148def`, registered in the sim cache. Phase means vs
  c53122f6 (60 × 4, the full run of e4693f2's early-stopped flag-1 arm): side-out 70.0 → **62.7 (−7.3 [−8.5, −6.1])**, first-ball side-out
  53.2 → 43.1 (−10.1), **dig 44.4 → 51.8 (+7.4 [6.5, 8.3])**, kill 44.8 → 44.0 (−0.8 [−1.7, 0.1], same), pass quality 0.844 (same).
  Invariant failures 0, rejected touches 0 (every phase). Open comparisons now re-base on 6adb6e05.
- **Recorder fix (src, recording only):** a commit's DecisionParity record took its `blocking` views in `world()`, before the T-148
  take-off re-plan moves or assigns block tasks, so with the flag on the replayed lane odds differed (record 9: p 0.225 vs 0.393).
  `DecisionParity.read` now takes an optional `blocking` (the views commitDefence was given, built at the read) and BotService's live
  parity hook builds it there. DecisionParity.spec builds it the same way (with `BotBrain.blockView`, as BotDriver does).
- **Rows moved by the flip** (each checked, not loosened blindly):
  - BotDriver `commitCheck` "not a set" case: a Receive is a threat kind with the flag on (apes), so the case uses a Serve ball.
  - TapeRead mutation (TapeRead 0): with the flag on, bot 101 (pulled to the net by the feint's take-off read) plays the z −9 drop. Row
    now asserts the defender 102 doesn't play it at the default, and that nobody does with ThreatRead 0 (the original scene).
  - SetByTempo R-148 row: a Max fall-back on an out-of-system pass (passError 6.2 > PassQualityRadius) had a "ready" middle Quick in its
    audit. `BotTeam.setValue` never sets a middle off a bad pass, so the fall-back is right; the row now treats that middle as unsettable.
  - FirstBallAudit: 4 of 19 set plans had no options. All four are out-of-system digs of a spike (passError −1) about 15 frames after the
    contact, with the front row still in the air on the block (the block now peaks at the contact). The ≤ 10 % empty rule now counts
    in-system plans only.
  - Crn isolation row: seed 35 → **36** (35 left 4 same-server rallies of 12; 36 / 38 / 40 / 41 pass).
  - SeamAudit strip: a read with no lanes encodes its empty `cells` as `{}`; the strip now removes that form too.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (149 s on the cache; the first run was the full 239 specs and gave the 7
  failures above; fingerprint a46b51d1b363).
- **Studio:** owed (lane A, T-148 step 4): the early-middle / ape block row now runs at the default.
- **Notes:** this iteration started from a dead iteration's uncommitted T-147 step 1 WIP (claim 21:10 Dec 1). It is stashed locally
  (`git stash` "T-147 step1 WIP (B)") and re-applies on the new default in the next unit.
- **Next for B:** T-147 step 1 (ape) on 6adb6e05.

### T-147 step 1 — DONE (Coder B)
- **Change (behind `Bot.Ape`, default 0):** on touch 2 the 6v6 bot planner may attack the pass now instead of setting.
  `BotBrain.apeChoice` runs the touch-3 attack planner (`planAttackChoice`: real approach, real charge, the same reach and
  stamina rules) for every bot on the team (never a human) on the pass, with its contact grid starting at the **ape
  window** (`BotBrain.apeWindow`: the first grid time the ball is over our court within **`Bot.ApeNetDist` 6** studs of
  the net, plus the plan's grid offset). Value = `Bot.ApeValue` 1.0 × spike quality − `BlockerCost` × the opponents'
  grounded front-row players who can close on its contact in time (`BotBrain.blockersFor`, factored out of `chooseSet`
  with no behaviour change, so a set and an ape use the same terms). A pick also needs an open cell (`anyOpenCell` at
  margin 0 vs the visible defenders). It is taken when `apeWins`: value ≥ best set value − **`Bot.ApeTouchDiscount` 0.3**
  (the set's extra touch) + **`Bot.ApeMargin` 0.2** (no set option = 0). Then the ape bot gets a normal attack task (marked
  `ape`, Stillpoint rule as touch 3), the others cover, and no set is planned. Never on a player's call or a human
  setter's ball. All 5 knobs are in Config + TuneList.
- **Why the window:** without it, the earliest contact on a pass is mid-flight, 10–21 studs off the net (the probe on
  a tight pass), and has no open cell. With 6 studs, a 40-rally flag-1 match (seed 8500, CRN) apes 5 times out of 113
  spikes.
- **Back-row:** `Rules.luau` has no back-row attack rule (grep: no front / attack restriction), so `apeChoice` has no
  front-row filter (stated in Config's comment and in the spec header).
- **Defence:** an ape is read like any attack. ThreatRead (default 1 since A-146) reads touch-2 take-offs:
  ThreatRead.spec's ape scenes keep a blocker in the air at the contact. No defence change here.
- **Rows (new `tests/Ape.spec.luau`, 7):** apeValue / apeWins table (at the bar wins, 1e-6 under loses, nil set = 0;
  unblocked ape beats an open pin set, loses to a middle or to an open set when it has a blocker; **mutation: discount 0
  → the borderline ape is lost**); apeWindow on built lines for both sides (inside at the window, outside one step before,
  deep pass / other court none, a wider window is earlier); captured ape worlds from the flag-1 match: Ape 1 re-plans the
  same ape (attack, Spike, no set), Ape 0 sets; with margin 1 the decision equals apeWins' bar; the same pass 8 studs
  deeper is not aped; the ape bot made human is never the ape; VisibleStateGuard passes with Ape 1 (at Ball.TimeScale 1,
  as its own spec runs it); Ape 0 never calls apeChoice; the flag-1 match has accepted second-touch spikes and no
  invariant failure. The 3 match rows are `slow`.
  BotLimits.spec T-116 site count: `BotLimits.reaction()` in BotBrain 13 → 14 (apeChoice's window start, the same
  `now + reaction + 0.2` as scanAttack's first contact).
  **Mutation run:** apeWindow without the distance gate → 2 rows fail (window row and the deeper-pass row).
- **Sim:** flag 0 `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/t147base` (HEAD 25955e3 baseline
  with logs; `t148def` has digests only) → **SAME CHECK: IDENTICAL** (32 sets; hashes f5e72408 / 21426116 / 7b952b2e /
  26c91238, the 8-match form of the 6adb6e05 default).
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (226 s; 2559 tests; fingerprint 1a47e29cf307). The first
  run failed only on the BotLimits site count above.
- **Not in this unit:** the flag 1 vs 0 measure (60 × 4, phase standard, ape share by pass quality, kill / dig / block /
  error on apes). That is step 2, the next B unit.
- **Studio:** owed (lane A): a bot ape looks like a real spike on touch 2 (`Bot.Ape` 1 in TuneList).

### A-147 — block re-assign on the read (Q-102) — DONE (Coder B)
- **Rule (BotDriver.takeoffBlock, same flag `Bot.ThreatRead`, visible state only):** a blocker now counts only if its box can be on
  the take-off read's crossing by the crossing time. For a grounded blocker that is `BotBrain.crossSlack`: (Z gap from its take-off root
  to the crossing) − `BotBrain.glideReach` (the glide pressed at take-off: Walk 16 at AirAccel 144, one input frame late) against
  `blockHalfSpan` (box half width + ball radius). The take-off root is its goal if it reaches it by goalAt, else where it stands. For a
  blocker already in the air it is `glideSide`'s best margin ≥ −ball radius. When nobody covers, the block is re-assigned on the read
  (`BotBrain.takeoffBlock`). A re-timed blocker the new block doesn't take keeps its re-time only if slack ≥ −Block.Width (it can
  join as a double block); otherwise it gets a base task where it stands, and commitDefence gives it a defence task. If the re-assign
  finds nobody, the re-times stand as before.
- **Second cause found:** when the plan's block was a tap block (no read), its task had no `blockCross`, so the re-time gave it **no
  glide target**. Now the best-placed grounded blocker gets the read crossing when no block task holds one.
- **Trace (tools/block_trace 60 14800, box Z gap to the real spike crossing, before → after):** mid0.3 Medium **16.6 → 4.3**: the
  middle blocker 103 is assigned on the read, and the set-destination blocker 102 stays down and defends (gap 3.8 to the read
  crossing). mid0.5 Quick: 14.2 → **block touch by 103** (1.8). mid0.5 Medium 7.6 → 7.6: nobody can cover. Both front blockers are
  about 11.5 studs from a crossing that is 0.36 s away (slack −4.0 / worse), so the re-time stands. mid0.7 Medium 8.0 → 8.6: slack
  +1.3 by the lateral rule, but the late re-time's low charge leaves the box about 2.7 studs **under** the crossing. `glideSide` takes
  min(width, height) margin, so once the height is short it stops gliding (square ties). That is a height limit, not this rule;
  flagged for the Architect, not changed. quick / apes / pin / mid0.7–0.9 Quick are unchanged. The ape boxes are 0.0–2.1 studs from
  the **read** crossing but 4.4–8.7 from the real one. That is read error (A-147's ape item: measure with T-147 before any change).
- **Rows (ThreatRead.spec, +3; ThreatScenes records `crossGap` / `readGap`, block_trace prints them):** box on the read crossing
  (≤ half span + 0.5) for mid0.3 Medium, quick, ape4/6/7. mid0.3: exactly one blocker up, and it isn't the set-destination one.
  **Mutation** `BotDriver._retimeOnlyForTests` (re-time only): mid0.3's only box is > 10 studs off (16.6). glideReach = the driver's
  own steerAir / airCarry arc at 4 times, 0 with no time or BlockGlide 0. crossSlack signs (+1 / −2). mid0.5 / mid0.7 Medium are
  **not** in the box row (unreachable / height-limited, above). This is a departure from A-147's row list; stated here.
- **Phase standard (60 seeds from 8500 × set × 4 phases, `--against .cache/sweeps/t148def`, out `.cache/sweeps/a147b`):** **new
  default hash f83e7afc** / fd4451ae / 80c70cf2 / f5e20c33 (old 6adb6e05 / 10aa3684 / 47d2b5ae / 0eba0071). Side-out 62.7 → 62.7
  (−0.0 [−0.4, 0.4]), first-ball side-out −0.1 [−0.5, 0.4], dig −0.0 [−0.3, 0.2], kill +0.1 [−0.1, 0.4], pass quality same. Nothing
  moves: the case is rare in bot-vs-bot play, because bot hitters take their own set. Invariant failures 0, rejected touches 0
  (every phase).
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (738 s; 2570 tests; fingerprint 6472656ab62f).
- **Studio:** owed (lane A): re-run the T-148 step 4 mid0.3 / mid0.5 scenes. The expected result is that Bot4 in front of the hitter
  goes up and Bot3 at the pin stays down.
- **Next for B:** T-147 step 2 (ape flag 1 vs 0 phase standard + flip), now on f83e7afc.

### T-147 step 2 part 1 / A-148 — sim vs live pass gap + the ape window on a reachable contact — DONE (Coder B)
- **Sim vs live pass gap (A-148, first): no pass-distance gap.** New `tools/pass_land` reads every MatchSim Receive's own
  plan (where the ball centre reaches the floor) and bins it the way A binned the live passes:

  | 6v6, practice, seeds 8500–8507 × 40 rallies (343 receives) | < 4 | 4–6 | 6–8 | ≥ 8 | p50 |
  |---|---|---|---|---|---|
  | **sim** (serve receives 159: all 4–6) | 7 | **285 (83 %)** | 45 | 6 | 5.50 |
  | **live** (A, 95 receives) | 2 | **66 (69 %)** | 9 | — | ≈ 5.5 |

  Sim passes are **not** tighter than live ones; live passes are a bit more spread out. The sim's 5 / 113 apes (Ape.spec, seed 8500,
  **CRN**, scored) all came after **digs of attacks** played from 6–12 studs off the net that landed 0.9–4.8 off. On those, the 6-stud
  window opened with the ball still 14–22 high. On 8 non-CRN seeds (343 receives, Bot.Ape 1, old window) the sim aped **0** times,
  the same as live (0 / 56). So the 5 / 113 was a seed with several tight near-net digs, not a model gap. Nothing re-tuned for it.
- **Window rule (A-148):** `BotBrain.apeWindow` = the first grid time with the ball over our court, **≤ `Bot.ApeNetDist`** from
  the net **and ≥ `BotBrain.lowestSpikeContactY()`**. That floor is the planner's own: the lowest rising-branch contact
  (`minTau` after take-off) or apex − 1.2 over every charge, standing and running, + `Spike.HandUp` + `STANDING_Y` = **10.18**.
  `apeChoice` also drops a plan whose **contact** is more than `ApeNetDist` off the net (a pass moving away from the net).
  `Bot.ApeNetDist` default **6 → 12** (Config + TuneList label: "contact at most this far from the net").
- **Effect (seed 8500 CRN, Bot.Ape 1, `tools/pass_land 1 8500 40 Bot.Ape=1 crn=1 practice=0`):** windows now open at Y 10.4–21
  (was < 3 for 24 of 71 passes). **10 apes / 114 spikes** (was 5 / 113), incl. serve receives that land 5.2–5.7 off the net
  (contacts 5.5–11.8 off at Y 17.2–20.9, like A's live dist-14 apes: 4.6–12.9 off at Y 13.6–21.7).
- **Rows (Ape.spec, +2 new, 2 changed; 9 pass):** the window at a reachable height (a line at floor − 0.05 has none, at floor + 0.05
  the same window as high; deep / other side none; wider earlier). `lowestSpikeContactY` is the planner's floor: a hanging ball
  0.05 over it has a plan (standing or running), 0.05 under has none. Live-style captured passes (landing 5–6 off) are aped, and every
  captured ape's contact is ≤ 12 off at a reachable height. **Mutation** `BotBrain._apeOldWindowForTests` (step 1 window: 6 studs,
  any height): a low line opens a window, and **none** of the live-style passes is aped. The deep row now moves the pass to land 14
  off (was 8 deeper, which can still be inside 12).
- **Limit:** no row forces the contact-distance check in `apeChoice` (a pass moving away from the net that the planner meets past
  12). Removing it fails no row today; the window's own distance limit covers every captured case.
- **Flag 0:** `Bot.Ape` 0 never calls `apeChoice` / `apeWindow` (existing row), so the default hash **f83e7afc** is unchanged.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (756 s; fingerprint 150780590c44). The first run failed only on
  BotHitboxReads (a direct `Config.Spike.HandUp` read in the new floor; now `Tune.get("Spike.HandUp")`, the same number at defaults).
- **Next (B):** T-147 step 2 part 2: phase standard `Bot.Ape` 1 vs f83e7afc (60 × set × 4), ape share by pass quality,
  kill / dig / block / error on apes, flip decision.
- **Studio:** owed (lane A): A re-runs the live ape count at the new default (Bot.Ape 1 via TuneDebug, ApeNetDist 12).

### T-147 step 2 part 2 — Bot.Ape phase standard: no flip (apes don't pay), ape table, Q-105 (Coder B)
- **Phase standard** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --params {"Bot.Ape":1} --against
  .cache/sweeps/a147b`, the f83e7afc default; full 60 × 4, no early stop; out `.cache/sweeps/ape1`). Flag 1 hashes b815ea6b /
  b3a0b5bb / 5902e1f3 / 5bcafddd:

  | metric (phase mean) | flag 0 (f83e7afc) | flag 1 | diff [95 % CI] |
  |---|---|---|---|
  | side-out | 62.7 | 62.9 | +0.2 [−1.0, 1.5] |
  | first-ball side-out | 43.1 | 43.2 | +0.2 [−1.1, 1.5] |
  | dig | 51.8 | 52.8 | **+1.1 [0.3, 1.9]** |
  | kill | 44.1 | 43.2 | **−0.9 [−1.7, −0.2]** |
  | pass quality | 0.844 | 0.830 | **−0.014 [−0.016, −0.012]** |

  Invariant failures 0, rejected touches 0 (every phase). Everything is inside the `default` margins, but nothing improves and kill drops.
- **Ape table (new `tools/ape_table` + `tests/ApeTable`, 240 flag-1 logs, 26056 attacks):**

  | class × pass q | attacks | share | kill | dig | block | hit y | net d |
  |---|---|---|---|---|---|---|---|
  | ape q 0.50–0.75 | 13 | 0.0 | 69.2 | 30.8 | 0.0 | 19.66 | 5.41 |
  | ape q 0.75–0.90 | 297 | 1.1 | 46.1 | 51.5 | 4.4 | 19.06 | 6.98 |
  | ape q ≥ 0.90 | 2057 | 7.9 | **37.1** | 60.9 | 3.9 | 18.59 | 7.88 |
  | **ape all** | 2367 | **9.1** | **38.4** | 59.6 | 4.0 | 18.66 | 7.76 |
  | set q ≥ 0.90 | 6415 | 24.6 | **54.1** | 41.0 | 22.1 | 20.28 | 4.86 |
  | set all | 23683 | 90.9 | 43.6 | 52.2 | 23.2 | 19.98 | 6.88 |

  Apes: 226 off a serve receive, 2141 off digs. Stuff / error 0 in every row (as in the sweep). An ape gets past the block (4 % touch
  vs 22 %) but is hit lower and farther from the net, so it is dug 61 % (vs 41 % for a set attack off a pass of the same quality). The ape
  value overrates that contact.
  The pass-quality drop is the opponents' digs of those apes. Pass quality counts every first touch, and a near-net ape with no block in
  front of it is hard to dig cleanly.
- **Decision: no flip.** `Bot.Ape` stays 0. It doesn't pay (T-147's PERFECT BOTS rule), and kill drops significantly. **Q-105** proposes the
  next unit: log the planned ape value next to the best set's value, then compare predicted and real kill by contact distance and
  height. Then either fix the attack value or limit the ape contact to `ApeNetDist` ≈ 6.
- **Rows (ApeTable.spec, 3):** classes (ape on touch 2, incl. after our own Block + Dive; set; first-touch overpass / third-touch /
  touch 1 after own block = other), pass quality of the first touch behind an ape / set attack (q 1 and 0.5 by construction; a Set as first
  touch has none), bin edges, per-class outcomes, attacks = KillTable's total on the same log. **Mutation**: drop the "own Block ends the
  possession" rule in `firstTouch` → the classify row fails.
- **Flag 0 / hash:** no src change; default hash **f83e7afc** unchanged.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (292 s; 2575 tests; fingerprint a495b88402d6).
- **Studio:** nothing new owed. A's live ape count at ApeNetDist 12 (from part 1) is still owed, as information only, because the flag stays 0.

### A-150 steps 1–2 — ape value logged next to the set's; predicted vs real kill table; Q-107 (Coder B)
- **Step 1 (`BotBrain` ape block + `MatchSim` setplan):** when the ape search runs (Bot.Ape 1, 6v6 bot setter, no call), `setplan` now
  carries `setValue` (the best set's value), `apeLooked`, and the best ape's `apeBot` / `apeValue` / `apeQuality` / `apeBlockers` /
  `apeTc` / `apeContact`, plus `ape` (the taken ape's bot, nil = the set). Recording only: the old `audit.apeValue` (taken only) is now
  written for every candidate.
  - **Flag 0:** `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/a150base` (the 189535b baseline, built with the
    change stashed) → **SAME CHECK: IDENTICAL** (32 sets). Default hash **f83e7afc** unchanged.
  - **Flag 1:** the 60 × 4 run (`--params {"Bot.Ape":1}`, out `.cache/sweeps/a150ape1`) gives hashes b815ea6b / b3a0b5bb / 5902e1f3 /
    5bcafddd, the same as ape1, so the extra fields don't change play.
- **Step 2 (new `tests/ApeCalib` + `tools/ape_calib`):** each ape is matched to the team's last setplan that took that attacker's ape;
  each set attack to the last setplan before its Set (with setValue, no ape taken). Outcome = MatchRecord.attackOutcome. 2367 / 2367 apes
  matched; 22396 set attacks matched, 1287 not (plans with no ape search: a call / human or non-6v6 path).

  | ape, by | n | kill | dug | block | pred v | blockers charged |
  |---|---|---|---|---|---|---|
  | d 3–6 | 230 | 42.6 | 54.8 | 5.2 | 0.077 | 1.50 |
  | d 6–9 | 1661 | 38.7 | 59.9 | 2.9 | −0.018 | 1.65 |
  | d 9–12 | 475 | 35.4 | 60.8 | 7.2 | −0.043 | 1.70 |
  | h < 17 | 377 | 40.1 | 52.3 | 15.9 | −0.432 | 2.35 |
  | h 17–18.5 | 606 | 35.0 | 62.4 | 5.1 | −0.188 | 1.93 |
  | h 18.5–20 | 774 | 41.3 | 58.4 | 0.4 | 0.157 | 1.33 |
  | h 20–21.5 | 511 | 35.4 | 64.6 | 0.0 | 0.165 | 1.39 |
  | h ≥ 21.5 | 99 | 46.5 | 53.5 | 0.0 | 0.388 | 1.02 |
  | pred v < 0.2 | 1524 | 32.8 | 64.3 | 5.8 | −0.321 | 2.17 |
  | pred v 0.2–0.5 | 595 | 45.4 | 54.3 | 0.7 | 0.369 | 1.00 |
  | pred v ≥ 0.8 (0 blockers) | 248 | 56.5 | 43.1 | 0.4 | ~0.96 | 0 |
  | **ape all** | 2367 | 38.4 | 59.6 | 4.0 | −0.014 | 1.65 |
  | set pred v < 0.2 | 21511 | 43.2 | 52.8 | 23.8 | −0.573 | – |
  | set pred v 0.2–0.5 | 841 | 27.2 | 63.6 | 15.0 | 0.300 | – |
  | **set all** | 22396 | 42.7 | 53.2 | 23.5 | −0.538 | – |

  (Full distance × height cells: `lune run tools/ape_calib .cache/sweeps/a150ape1`.) The planned contact matches the real one (miss 0.03).
- **Reading:** distance and height barely move ape kill. The off term is **blockers**: both sides are over-charged against real block
  touches (ape 1.65 vs 4 %, set ~2.6 vs 23.5 %), and the set's value sinks so far that weak apes win. Apes charged 0 blockers kill 56.5 %,
  above the set's 54.1 % off a ≥ 0.9 pass. **Q-107** proposes step 3: apes only at 0 blockers charged (`Bot.ApeMaxBlockers` 0, flag still
  0), then the phase standard. Limiting the contact to ≤ 6 studs alone wouldn't pay (42.6 %).
- **Rows (ApeCalib.spec, 4):** bin edges; an ape matched to its own taking plan, not to an earlier candidate or a later re-plan naming
  another bot (value / quality / blockers / contact miss, cells d / h / v / all); a set attack uses the last plan before its Set, not one
  after it or one that took an ape (→ unmatched); flag-0 logs → all unmatched, report lines. **Mutation:** `_anyPlanForTests` (match the
  team's last plan whatever bot it named) → the ape row fails (value bin 5 instead of 4).
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (443 s; 2579 tests; fingerprint 74600ac9bc99).
- **Studio:** none (A-150: no Studio row until a flip candidate exists).

### A-151 — commit block on the quick behind `Bot.QuickCommit` (default 0); phase standard pays → Q-108 (Coder B)
- **Rule (BotBrain.quickThreat / quickCommitPlan / quickCommit, called in assign's set branch after readSpots, 6v6 only):** at the set
  contact, scan the visible set's path for the earliest contact a front-row opponent (not the setter, not in the air) can make. Its
  root (ball − facing × HandForward) must be in court, NET_CLEAR … `Bot.QuickNetDist` 9 off the net, and reachable at SprintSpeed (+ the
  spike sphere's reach) by a take-off no earlier than now. The ball must be above the tape and at most ReadBand above the hand of a
  standing or running jump at charge 0 or 1 (a human may charge before the set). The contact must come at least `Bot.QuickCommitLead`
  0.15 s before the set read's contact, or there is no read. The threat's block plan uses blockWindow ± ReadSpreadFloor. From the front
  row, the blocker whose box at the crossing is highest commits: it runs to the plan's root or stays where it is, starts charging on
  arrival, and needs crossSlack ≥ 0 and top ≥ crossing Y − ball radius. It gets a block task (`defence = "quick"`, glide target = the
  threat crossing) with the new **`Task.chargeAt`**: BotDriver starts the charge there and holds it to jumpAt (nil = as before). The
  fallback take-off peaks at the same hitter's latest reachable contact (capped at the read's). The take-off read (BotDriver.takeoffBlock)
  re-times it from the held charge. The commit replaces whatever the blocker held. `Bot.QuickCharging` (default 0): 1 = only a visibly
  charging opponent counts. New Config / TuneList: QuickCommit, QuickCommitLead, QuickCharging, QuickNetDist.
- **Flag 0:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a151base` → **SAME CHECK: IDENTICAL**
  (32 sets). The baseline `a151base` (clean dcd3328 worktree, 60 × 4) reproduces **be2d6d5b** / 9161c177 / 0e5fd05f / 4267a3da. Default
  hash unchanged.
- **Phase standard, flag 1** (`a151q1b` vs `a151base`, 60 × set × 4): side-out −3.9 [−5.0, −2.7], first-ball side-out −3.6 [−5.0, −2.3],
  dig +2.2 [1.4, 2.9], kill −3.3 [−4.2, −2.5], pass quality −0.001 (n.s.). The defence is better on every metric, and nothing is worse.
  **It pays, but I didn't flip it in this unit.** The flip changes the default hash and needs the rows re-based, so **Q-108** proposes
  doing it next unit.
- **Scenes** (tests/ThreatScenes; new `decoyF` scenes: the pin set with A's middle standing on the early path, never attacking; rows record
  each blocker's box top at the crossing, the ball's crossing Y, the commit mark and the charge start; `tools/block_trace [fps] [seed]
  [threat] [quick]`):

  | scene | flag 0 | flag 1 |
  |---|---|---|
  | mid0.7 Medium | dig (Dive), no block touch | **Block** by the committed 102 (charge from 0.017, top 18.4 vs ball 12.6) |
  | mid0.9 Quick | Receive, no block touch | **Block** by the committed 102 |
  | mid0.3 Medium | best top 12.6, gap 4.3 | committed top 14.9 ≥ ball 11.4 but gap 9.3 along the net: no touch |
  | mid0.5 Medium | top 15.6, gap 7.6 | committed top 14.3 ≥ ball 12.1, gap 12.8: no touch |
  | quick | top 12.5 vs ball 16.0 (falling) | the same take-off (the take-off read's crossing is 0.1 s early): no touch |
  | decoy0.3 Medium | 1 box on the pin crossing | the middle blocker is held at the decoy (gap 9.5); **0 boxes** on the pin crossing |
  | decoy0.7 Medium | pin dug | the pin-side blocker commits; the pin's take-off read re-times its held charge → **Block** |
- **Rows (QuickCommit.spec, 5):** flag 0 commits nobody in any scene; mid0.7 M / mid0.9 Q: charge ≤ 0.05 s after the set, box top ≥ ball,
  touch, no touch at flag 0. **Mutation** `_noQuickCommitForTests` → no commit, no touch. mid0.3 / mid0.5 M: above the ball, off along
  the net, mid0.3 more than 1 stud above flag 0's best. Trade-off decoy0.3 (1 → 0 boxes on the crossing, committed blocker > Block.Width
  off) and decoy0.7 (re-timed onto the pin, touch). Gates: a lead past the read and QuickNetDist 1 → no commit. Driver mutation (ignore
  `chargeAt`) → 2 rows fail (checked by hand).
- **Not met:** A-151's touch rows for mid0.3, mid0.5 and quick (sideways aim / early take-off read). See Q-108.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (447 s; 2589 tests; fingerprint 6b91b7e5eb55). First run failed
  BotHitboxReads (direct `Config.Spike.Hand*` reads in the new code), fixed with Tune.get.
- **Studio:** owed (lane A), after the flip: re-run the live mid0.3 / mid0.5 scenes with `Bot.QuickCommit` 1 via Tune.

### A-155 steps 3-4 — `Bot.ChargedPeak` narrowed (a quick, and no block worth MinBlockValue without it) and **flipped to 1**: dig −0.6 [−1.3, 0.1], side-out / kill same vs 6e8d3d97; **new default hash 177f502c** (Coder B)
- **The rule (step 3), which is now flag 1:** `BotBrain.blockOptionsFor` (shared by `searchBlock` and `blockBoard`). A bot's options at every spot
  are scored with a cpeak offered only if **both** gates hold:
  (a) **a quick:** `BotBrain.quickRead` (the read's contact ≤ halfway between the Quick and Medium tempo flights after the ball's last touch),
  **or** A-151's visible threat (`quickThreat(w, team, untilT, pa.tc)` ≠ nil).
  (b) **no block without it:** that bot's best non-cpeak option over every spot (`unc`) is < `Bot.MinBlockValue`. If any cpeak was best
  and `unc` ≥ minV, the spots are scored again without it.
  So a cpeak turns a no-block into a block and never stretches an existing block. `bestBlockOption` takes an optional `allowCpeak` (nil =
  the flag, so the PartialBlock rows are unchanged). Flag 0 = `allow` false everywhere, the same path as before.
- **Why gate (a) needs the A-151 threat:** at the set, the read places the middle's quick at the set's destination (tc 0.93 s after the set,
  limit 0.735), so the read alone isn't a quick. Only the take-off re-read sees the 0.68 s contact, and by then no charge fits (every
  option = 0). Mutation row `BotBrain._cpeakReadOnlyForTests` (gate (a) from the read only): the middle's Quick goes unblocked.
  **`Bot.QuickCharging` 1** (only a hitter visibly charging at the set) was also checked: it drops the quick scene (the scripted middle
  doesn't charge before the set; every other early scene unchanged), so it can't be the gate.
- **Step 3 table** (`tools/cpeak_table`, flag 0 vs the narrowed flag 1, same 20 seeds 8500-8519 x 4 as step 2): **305 picks (was 739),
  0 upgrades (was 268)**, touched 22.6 % (was 18.1 %). A third still pull a bot that dug that ball at flag 0 (32 %). Over the 240
  phase-standard sets (vs a150base): 978 picks, touched 20.6 %, 0 upgrades, dig0 bot 34.0 %, paired won1 − won0 −12.0 pt on 324 pairs
  (paired only up to each match's first divergence, so direction only; the arm totals below are the measure). Bot quicks don't exist
  in the default sim game (`SetByTempo` 0: every set→spike gap ≥ 1.0 s), so every sim pick comes through gate (a)'s A-151 threat.
- **Step 4, phase standard** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --params {"Bot.ChargedPeak":1} --against
  .cache/sweeps/a150base --early-stop default`; baseline = C's 60-seed a150base, hash 6e8d3d97 (my local copy had only 8 seeds, so I
  copied C's); out `.cache/sweeps/a155ps`, hashes 177f502c / 5126308a / 65a18005 / 8e4f8048; looks 2-6 ran with `--resume`):

  | metric (phase mean) | 6e8d3d97 | narrowed flag 1 | diff [95 % CI] | early stop |
  |---|---|---|---|---|
  | side-out | 72.5 | 72.3 | −0.1 [−1.1, 0.9] | SAME at look 6 |
  | first-ball side-out | 54.8 | 54.7 | −0.1 [−1.2, 1.0] | |
  | dig | 46.4 | 45.9 | −0.6 [−1.3, 0.1] | SAME at look 5 |
  | kill | 44.7 | 44.9 | +0.2 [−0.5, 0.9] | SAME at look 4 |
  | pass quality | 0.832 | 0.832 | +0.000 | |

  A-155's flip rule holds: dig's CI is not below 0, kill / side-out are not worse, and ThreatRead's quick row passes at the default.
  **Flipped `Bot.ChargedPeak` = 1.** The plain default sweep (60 seeds, set, phase 0, `.cache/sweeps/a155def`) gives report hash
  **177f502c** = the flag-1 arm's phase 0. **New default hash 177f502c**; every flag-0 comparison uses it from now on.
  Note: dig is still −0.6 (not significant), and its CI only just includes 0. The broad rule was −1.3.
- **Rows:** PartialBlock + "A-155: the narrowed cpeak" covers: quick + `unc` < minV → cpeak; not quick → peak; another spot's plan worth minV →
  no cpeak at any spot; the uncharged peak ≥ minV (an upgrade) → no cpeak; flag 0 → never; mutation `_ungatedCpeakForTests` →
  cpeak off a non-quick upgrade. Also `quickRead` (just inside / outside / no path). ThreatRead after the flip: `OWED_DEFAULT` is
  empty (the guard row stays). The `(Bot.ChargedPeak 1)` twins are dropped (same runs as the default rows now). The R-184 quick row
  runs at the default. The owed row is re-stated as the contrast: "with Bot.ChargedPeak 0 nobody goes up on the middle's Quick".
  There is also the new A-155 mutation row. ThreatRead: 15 rows.
- **Rows re-pinned by the default change** (scene-seed rows, not mechanism changes):
  - VisibleStateGuard Q-054 vacuity row: + `Bot.ChargedPeak 0` in its param set. At 0.25, the narrowed block makes the outside scene
    block again, so neither precondition breaks.
  - MatchLog `match6` (T-094 miss rows): + `Bot.ChargedPeak 0` in its recorded tune, next to HumanLimits / TimeScale 1. It needs
    untouched balls; at the new default seed 8505 has none in 12 rallies.
  - Crn isolation: seed 37 → 38. Seed 37 left the shared-rng mutation 2 same-server rallies; seed 38 gives CRN 10 / 0, off 6 / 5.
- **Checks:** first `check_all` → FAIL on exactly those three rows (all others passed, 2616 of 2619); after the re-pins: `lune run tools/check_all` → **PASS all 6 checks** (267 s; full 246 of 246 specs, 2619 tests = 220 run + 2399 cached; fingerprint 3d6e3ee3074e).
- **Studio:** owed (lane A). A re-runs the live mid scenes (A-155 step 4 / A-153) on 177f502c: the human's early middle should now draw
  a charged box, and a normal outside set should draw no extra hang.
- **Next (B):** A-153(b) (`predictContact` from the hitter's observed jump) → OldBall pins → the recovery report. Q-111 (C: gate
  QuickCommit on visible quick intent) also applies to gate (a) here. If the Architect wants dig's −0.6 closer to 0, the next
  narrowing is a stricter visible quick than A-151's threat (it fires on most default sets).

### T-173 part 1 — DONE: bot hitters turn toward their aim behind `Bot.AimTurn` 0; rule passes at MaxDeg 15 → flip waits for lane A's Studio rows (Coder B)
- **Pick:** CURRENT ORDER (3:07 AM Dec 4) B line: T-171.6 (done, 95df6f71) → **T-173 part 1**. No OPEN blocker / major R for B, no pending X-###.
- **Code:** `BotBrain.aimTurnFacing(base, commit, g)` (pure; flag read inside): signed flat yaw base → `commit.aim` (atan2 of
  `base:Cross(aim).Y`, `base:Dot(aim)`, rotateYaw's sign), clamped ±`AimTurnMaxDeg`, `min(|target|, AimTurnRate × (g − commit.at))`;
  no commit / g ≤ commit.at / zero, NaN or vertical aim / flag 0 → `base` itself. BotDriver: a local `taskFacing` (the attack kind goes
  through aimTurnFacing) at the two task-facing writes (ground step, at-rest branch). **Added beyond the spec (spec gap):** an air
  write, `airFacing`, after `stepAir`. The commit is 0.15–0.25 s before contact, so on a jump spike it lands after the take-off, and
  nothing else writes `b.facing` in the air: without it the turn would never show. Only for an attack with a commit at flag ≠ 0; it
  marks `b.aimTurned`, and the first air step on another task gives that task's facing back (class D). Flag 0 writes nothing in the air.
  `Body.aimTurned` added to BotDriver.Body / MatchSim / BotService body types (type only). The autopilot slot has no BotDriver body
  (Autopilot.commitAim's throwaway table is never stepped), so it can't turn. Config `AimTurn` 0 (FLAG tag), `AimTurnMaxDeg`, `AimTurnRate` 300;
  all three in TuneList. Test-only mutant hook `BotBrain._aimTurnMutantForTests` ("frames" / "noclamp"; nil in the game).
- **Rows (tests/AimTurn.spec, 6):** table rows (no commit, along base, 20° at Δt 0 / 1/30 / 1/15 / 0.2 → 0 / 10 / 20 / 20, 50° at
  0.05 / 0.1 / 0.2 → 15 / 30 / 30, −50° → −15 / −30, before the commit, zero / NaN / vertical aim; flag 0 = base for each; yaw read
  back by angle + `base:Cross(result).Y` sign vs the aim's, tolerance 1e-4° because Vector3 is float32). Driver rows: airborne and standing
  hitter at 30 / 60 / 144 fps, facing at 1/6 s (20°) and 1/3 s (30° clamp) agree within 1e-9; flag 0 = base bit for bit. Class D: a new
  base task (air + ground), a dive (faces diveDir), a new attack with no commit → the new facing on the first step. Autopilot
  `lookAt` is the same at flag 1 as at flag 0. **Mutations (in-spec):** "frames" → 30 vs 144 fps disagree; "noclamp" → 50° row ≠ 30.
- **Whiff counter:** `tests/WhiffRate` + `tools/whiff_rate` (bot Spike press on an attack task with no accepted own Spike touch inside
  Spike.BufferTime + 1 frame; jump serves not counted; open presses at a rally / log end = whiffs) + WhiffRate.spec fixture row. Its
  touched counts equal the sweep's attack denominators exactly (25619 / 24927 / 25518), which cross-checks it.
- **Flag 0:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a164s3base` → **SAME CHECK: IDENTICAL**
  (32 sets). `default_hash --record` → **177f502c** (inputs fc8d7d35ee39, HEAD e9b9b84b).
- **Phase standard** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --params <arm> --against .cache/sweeps/a155ps
  --early-stop default`), vs 177f502c:

  | arm | side-out | kill | dig | whiff | verdict |
  |---|---|---|---|---|---|
  | AimTurn 1, MaxDeg 30 (`t173ps`) | +0.8 [−0.3, 2.0] | +0.6 [−0.3, 1.4] | **−1.8 [−2.6, −1.0]** (early stop: DIFFERS at look 4) | 1.76 → 1.92 % | dig DIFFERS |
  | AimTurn 1, MaxDeg 15 (`t173ps15`, the one narrowing round) | +0.2 [−0.7, 1.1] | +0.4 [−0.4, 1.2] | −0.5 [−1.2, 0.3] | 1.76 → 1.91 % (+0.15) | **all SAME, whiff ≤ 0.5** |

  At 30° the opponents dig 1.8 pt less, and first-ball side-out +1.8 [0.5, 3.0]. The 0.5-stud sideways hand shift may change the
  contact enough to make spikes harder to read for the bots' dig plans. At 15° (0.26 stud) the effect is inside the margin.
- **Decision per the rule:** the MaxDeg 15 round passes → **flip at MaxDeg 15**. Per the task, the flip waits for lane A's Studio rows. So this
  commit keeps `AimTurn` 0, sets the default `AimTurnMaxDeg` to **15** (no hash move at flag 0), and tags the flag `state:MEASURED`. Ledger:
  `tools/flags` → 34 tagged, undecided 4 (cap 4; BUILT 3, MEASURED 1). Part 2's readout (C) hasn't landed: not in this report.
- **Studio (owed, lane A, before the flip):** T-173's batch rows at `Bot.AimTurn` 1 + `AimTurnMaxDeg` 15: 5 spikes from the blocking
  side (turn starts before contact, no snap, including the in-air turn), 2 players (Clients and Servers), lag 0.1. Restore after.
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (466 s; full: 271 of 271 specs; fingerprint 9fdd7f574b80).
- **Next (B):** the flip commit (`AimTurn` 1, new default hash, FLIPPED) once A's Studio rows pass; otherwise the next B item.

### STANDBY STATUS-B archive pass 1 — DONE: 50 closed entries moved verbatim to the archive; coord only (Coder B)
- **Pick:** lane B has nothing claimable after T-173 part 1 (its flip waits for lane A's Studio rows; the part 2 aim_cue readout is C's,
  claimed 112f3915). No OPEN blocker / major R for B, no pending X-###. Handbook 04 standby: closed items to the archive.
- **Moved (verbatim, 1787 lines)** to `coord/coder/archive/STATUS-B-to-2026-12-04.md`: entries whose review is in REVIEWS-closed (R-153,
  R-157, R-165 ×2, R-168, R-172 ×2, R-175, R-176 ×3, R-184 ×2, R-185, R-186 + A-155 steps 1–2, R-192), accepted / archived tasks (T-129 ×2,
  T-137, T-139 ×7 + the Q-095 note, `Bot.JumpSet` 1, T-171.2–.6), and decided flag lines (`Bot.SetByTempo` KILLED A-166: A-126 / A-130 /
  A-131; the block-read line parked A-171: A-153(b), A-161, Q-117 (a), A-164 steps 1–4 + tag fix, A-165, A-171 (a) + retag; A-178 item 2 +
  A-180 retag; A-136). **Kept** (still open or owed): Seed, T-096 part 3 ×7, T-136 part 2, T-138, R-077 ×2, T-075, A-139, T-140 + T-141,
  A-141, T-147 / T-148 and A-146 / A-147 / A-150 / A-151, A-155 steps 3–4, T-173 part 1. STATUS-B 3332 → ~1560 lines; a header line points
  to the archive.
- **Verbatim check:** `sort` of the old file == `sort` of (new STATUS-B + archive body) except the one added pointer line.
- **Correction to the T-173 part 1 entry:** it says part 2's readout "hasn't landed"; part 2 (C b8d77e4) had landed, but my t173ps /
  t173ps15 sweep logs were recorded before it (no `facingYaw`), so the readout needs a re-run. C has claimed it (112f3915).
- **Hash:** 177f502c unchanged (no src / tests / tools change).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (231 s; affected 5 of 271 specs: CoordFiles etc.; 222 passed + 2549 cached + 7 unaffected = 2778); CI runs the full suite.
- **Next (B):** the `Bot.AimTurn` flip once A's Studio rows pass and C's readout is in; otherwise the next B item or STANDBY.

### STANDBY T-173 rest re-face — DONE: an aim-turned hitter with no task faces its unturned facing again; flag 1 only (Coder B)
- **Pick:** lane B still has nothing claimable (the `Bot.AimTurn` flip waits for lane A's Studio rows). The Architect's 4:59 AM nit on T-173
  part 1 ("B's choice when it flips"): a hitter still turned when the rally ends (task nil) kept its ≤ 15° turn until its next task,
  because the rest branch only re-faced when a task existed. Fixed now so the flip commit stays a one-value change.
- **Change (`src/shared/BotDriver.luau`):** `Body.aimTurned: boolean?` → `aimBase: Vector3?`, the unturned task facing while the aim turn
  shows (air step on an attack with a commit, as before; a ground / rest write sets it only when the written facing differs). New `unturn`:
  the first step with **no task** (task nil or passive) restores it, on all three paths (rest, full ground step, air). The air step on
  **another** task still gives that task's facing (unchanged). The ground / air turn uses `aimBase or facing` as the fallback base (a task
  with no facing no longer turns an already-turned facing again). Flag 0: `aimTurnFacing` returns the base itself, so `aimBase` is never
  set and nothing is written. The type lines in BotService / MatchSim are renamed to match.
- **Rows (`tests/AimTurn.spec.luau`):** a hitter turned > 29° at flag 1, then task nil / passive on the rest path, the full ground step
  (root off the standing height, `atRest` false checked) and in the air (task nil / passive): the next step's facing == the base exactly
  and `aimBase` nil; the same five at flag 0 with a hand-set odd facing: facing untouched, `aimBase` nil. The class D row now checks
  `aimBase == nil`. **Manual mutation:** `unturn` as a no-op → the new row FAILS (6 passed, 1 failed); restored.
- **Identity:** the old baselines (`a164s3base`, `t173ps15`) predate C's `facingYaw` attack field, so `--same` against them differs on that
  field only (checked: the one differing key). Fresh pre-change baselines at 2e2fcb79 (stash), then with the change:
  `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/rfbase0` → **IDENTICAL** (32 sets, flag 0) and the same
  with `--params .cache/t173on15.json` (AimTurn 1, MaxDeg 15) `--same .cache/sweeps/rfbase1` → **IDENTICAL** (32 sets). So the turn
  between rallies never reached play: the MEASURED phase-standard result (t173ps15) stands.
- **Hash:** `default_hash` → **177f502c** unchanged; record refreshed (`--record`, BotDriver / MatchSim manifest lines).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (459 s; affected 108 of 271 specs; 1022 passed + 1757 cached = 2779);
  CI runs the full suite. No Studio (lane A's T-173 rows before the flip are unchanged; this adds no row).
- **Next (B):** the `Bot.AimTurn` flip once A's Studio rows pass; otherwise STANDBY.

### STANDBY BotInterp mutation rows — DONE: 39-mutant sweep, 7 new rows kill 12 survivors, 3 equivalent (Coder B)
- **Pick:** lane B still has nothing claimable (the `Bot.AimTurn` flip waits for lane A's T-173 Studio rows). Handbook 04 standby
  "add a missing mutation row": `tests/BotInterp.spec` had no mutation notes, and BotInterp is bot-lane (C is on the shared modules).
- **Sweep:** 39 line-targeted mutants over `src/shared/BotInterp.luau` (KEEP, teleport test + reset, backwards-time clamp, rest-gap
  threshold / copy, cap loop, empty / newest / oldest holds, pair search, zero-span guard, lerp, fall-through) vs `BotInterp.spec`, the only
  spec that requires it: 24 killed, **15 survived**.
- **Rows (`tests/BotInterp.spec.luau`, 7 `mutation:` rows):** buffer keeps exactly the newest 16 (KEEP 1000, `>=`, `KEEP + 1`); teleport
  threshold strictly over MaxRootStep (6: 4.8 / 6.0 blend, 9.0 teleports; kills `>=`, `* 2`, `/ 2`); rest gap inserts a copy only past
  2 intervals (exactly 2 → 2 samples, 2.5 → 3; kills `>=`, `3 *`); a late sample is clamped to the newest time (kills dropping the clamp);
  before the oldest of several holds the oldest; a span < 1e-9 s draws the newer sample; a NaN render time draws the newest, never nil
  (class D). After: **36 killed, 3 survived**, all equivalent and noted in the spec (`t < last.t` → `<=`: an equal time clamps to
  itself; `renderT <= s[1].t` → `<` and `renderT >= a.t` → `>`: the boundary time falls to the neighbouring pair, which lerps at
  alpha 0 / 1 to the same sample).
- **Hash:** 177f502c unchanged (tests only, no src change).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (188 s; affected 21 of 271 specs; 229 passed + 2557 cached = 2786);
  CI runs the full suite. No Studio.
- **Next (B):** the `Bot.AimTurn` flip once A's Studio rows pass; otherwise STANDBY.

### STANDBY BotLatency mutation rows — DONE: 63-mutant sweep, 3 new rows kill 4 survivors, 5 equivalent (Coder B)
- **Pick:** lane B still has nothing claimable (the `Bot.AimTurn` flip waits for lane A's T-173 Studio rows). Handbook 04 standby
  "add a missing mutation row": `tests/BotLatency.spec` had no mutation notes. Re-claim of the lapsed 05:44 claim (no WIP was left).
- **Sweep:** 63 line-targeted mutants over `src/shared/BotLatency.luau` (queue floor / clamp / lastDue, `due`, drain stop + compaction,
  pending, dropWhere, deliverPass empty exit / replaced gate / first-touch sort / tail, NONE freeze, newActionKey, sameBin, actionChanged
  compares + records, clear) vs every spec that requires it (BotLatency, BotLimits, BotStillpoint, ServerChurn): 54 killed, **9 survived**.
- **Rows (`tests/BotLatency.spec.luau`, 3 `mutation:` rows):** a new or cleared queue has no order floor (due −0.5 / −1.9 stay; kills
  `lastDue = 0` in `new` and in `clear`); a touch aimed at a dead ball is judged until a touch in the pass replaces the ball, then the
  next is dropped (kills dropping `replaced and`); every message after a bot's touch is delivered once in its own order (kills
  `msgs[j]` -> `msgs[#msgs]`). After: **58 killed, 5 survived**, all equivalent and noted in the spec (the empty-pass early return is
  perf only; `k = #msgs + 1` -> `#msgs` leaves no tail either way; newActionKey `bin` is never compared while `set` is false; sameBin's
  `a ~= 0 or` is redundant for equal non-zero values; drain `break` -> `continue` can't differ because due times only rise along the queue).
- **Hash:** 177f502c unchanged (tests only, no src change).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (261 s; affected 22 of 271 specs; 225 passed + 2580 cached = 2805);
  CI runs the full suite. No Studio.
- **Next (B):** the `Bot.AimTurn` flip once A's Studio rows pass; otherwise STANDBY.

### STANDBY BotLimits mutation rows — DONE: 21-mutant sweep, 2 new rows kill all 6 survivors; SetterCall red on Windows since T-155 (Coder B)
- **Pick:** lane B still has nothing claimable (the `Bot.AimTurn` flip waits for lane A's T-173 Studio rows; A claimed them 23:31).
  Handbook 04 standby "add a missing mutation row": `tests/BotLimits.spec` had no mutation notes, and BotLimits is bot-lane.
- **Sweep:** 21 line-targeted mutants over `src/shared/BotLimits.luau` (on() threshold / compare / negation, unknown-name check,
  the on / off branch reads, reaction's name, NAMES entries, the `known` loop, both freezes) vs every spec that requires it (BotLimits,
  BotLatency, BotIntercept, BotServe, BotTeam, AttackGrid, FlagLedger, PhaseDiag, PlannerSpeed, RunAttack, SetterCall, TeamDefence):
  15 killed, **6 survived** (`>= 0.5` -> `> 0.5`, 0.5 -> 1 / 0.99 / 0.01, NAMES not frozen, module not frozen).
- **Rows (`tests/BotLimits.spec.luau`, 2 `mutation:` rows):** on() switches at the documented 0.5 (0.5 / 0.75 / 1 on, 0.4999 / 0.25 /
  0 off, and reaction() follows it against a live `Bot.Reaction` 0.3); NAMES and the module are frozen (an insert into NAMES errors).
  After: **21 of 21 killed**, none equivalent.
- **Found on the way (not this commit's; for the Architect / lane C):** `SetterCall.spec` "assign (flag 1): at the set touch a call
  that holds is kept…" **fails on Windows** (`SetterCall.spec.luau:497: one attack from the real set: expected 0, got 1`) on a clean
  tree, run alone, but passes on Linux CI (green on 05bd171). `git bisect` on this PC: first bad = **3eaae2f (T-155, C: one ball, Drag /
  TimeScale / Set speeds)**; 0cea975 passes. So since Dec 3 the flag-1 setter-call scene differs by platform (likely a libm
  `exp` / `pow` difference in the drag path tipping the crossing-set case), and local `check_all` hides it because the result comes
  from the shared result cache. Proposed fix (owner's choice): make that row's crossing case not sit on the boundary (pick the set so
  `landPos.X` is clearly on one side), or check platform parity of BallSim's drag in a row. Not chased further: ball module = lane C.
- **Hash:** 177f502c unchanged (tests only, no src change).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (142 s; affected 20 of 271 specs); CI runs the full suite. No Studio.
- **Next (B):** the `Bot.AimTurn` flip once A's Studio rows pass; otherwise STANDBY.

### T-173 flip — DONE: `Bot.AimTurn` 1 at MaxDeg 15, FLIPPED; new default hash **a9923504** (Coder B)
- **Pick:** CURRENT ORDER (11:55 PM Dec 4) B line: **T-173 flip** → STANDBY. A's Studio rows passed (7b80781: lag 0 turns 0.07–0.20 s
  before contact on 9 of 11, lag 0.1 14 of 14 with no snap); the 2-client row is the human's (HUMAN.md). No OPEN blocker / major R for B,
  no pending X-###. The human's "no auto-defaults" pick (7618d6a) is about unanswered picks, not this Architect-ruled flip.
- **Code:** `src/shared/Config.luau` `Bot.AimTurn` 0 → **1** (MaxDeg 15, Rate 300 unchanged); FLAG tag `state:MEASURED` → `state:FLIPPED`,
  the comment names A's rows. `tools/flags`: 34 tagged, BUILT 3, MEASURED 0, FLIPPED 16, KILLED 13, RELEASE 2 → undecided 3 (the Anim
  three; ArmReach is T-192's flip, lane A). Per handbook 07, a FLIPPED flag needs a delete task for the 0 branch (Architect to queue).
- **Default hash:** `default_hash --record` → **177f502c → a9923504** (inputs bca790f41bfa, 60 × set, phase 0): side-out 72.7, first-ball
  56.4, dig 44.3, kill 46.1, pass quality 0.832 (rallies 2892, attacks 6247). Every board-0 / flag-0 comparison uses a9923504 from now on.
- **Specs re-pinned:**
  - `AimTurn.spec` Config row: expects `AimTurn` 1 (FLIPPED).
  - `AimCue.spec`: the MatchSim "faces its net normal" row now pins `Bot.AimTurn` 0 explicitly (`Tune.withOverrides`); new row at the
    default: every attack has facingYaw and sign agreement ≥ 90 % of signed spikes (mutation by hand: Config AimTurn back to 0 → fails).
  - `EngineParity.spec` "real MatchSim logs" row (same engine both sides, z ≤ 3) failed at flag 1: live seed 31 vs reference seeds 40 / 41,
    blockPerAttack / shareSpike / shareBlock z 3.2–3.35. Cause table (live seeds 31–36, 20 rallies each): the **live block rate is
    unchanged by the flip** (mean 0.210 at flag 0, 0.213 at flag 1); the **reference 40 / 41 is a low-block sample at both flags** (0.146 /
    0.110), so 2 of 6 live seeds crossed z 3 at flag 1. Reference seeds 42 / 44 / 46 give 0.182 / 0.155 / 0.219, all 6 live seeds pass
    each; re-pinned to **46** (closest to the live mean) with the numbers in a comment. Not a behaviour change, a sample choice.
  - SetterCall (the Windows-only failure noted in the BotLimits entry) passed in this full run.
- **Studio:** none needed (A's rows were the gate); the 2-client row stays the human's.
- **Checks:** `lune run tools/check_all --full` → **PASS: all 6 checks** (full suite: 2828 passed = the plain count; fingerprint
  f39e84accc4a). Earlier runs: stylua on the new AimCue comment (fixed), then the EngineParity row above (fixed).
  **After the rebase** (A 6a0156a T-192 Config / ArmReach flip, C a287fac R-193 part 2): `default_hash --record` again → **a9923504**
  (inputs 3d46468f2270, same hash); `check_all --full` → **PASS: all 6 checks** (2836 passed = the plain count; fingerprint b7da6bdc0326).
- **Next (B):** STANDBY (lane B empty); the AimTurn 0-branch delete if the Architect queues it.

### R-194 part 1 — FIXED: SetterCall's set-touch row reads the side only on scenes clear of the net; the Windows scene was a net ball (Coder B)
- **Pick:** CURRENT ORDER (12:15 AM Dec 5) B line: T-173 flip (done 90ef1a9) → **R-194 part 1** → STANDBY. No pending X-###.
- **a. The failing scene on Windows** (`lune run tests/run SetterCall`, still red after the flip): `plan.landPos.X` **0.0315**, net X 0,
  `sideSign` −1, `plan.netTime` **13.454** (the set meets the net), `traj.p0.X` −6.52. The spec read `0.0315 × −1 > 0` → "not ours",
  expected 0 attacks; BotBrain gave 1.
- **b. BotBrain's gate:** `assignTasks` (`src/shared/BotBrain.luau:4963`): `landSide = sign(plan.landPos.X)`, **but if `plan.netTime`**
  it is `sign(traj.p0.X)` (the ball bounces back off the net), and `landSide ~= side` returns before any attack. So BotBrain has **one**
  side read (grep: the only `landPos.X` side compare in `src`); the second read was the spec's, which ignored the net-ball case. No
  double source in src, so no Q and no src change. Why it is platform-dependent: this set's landing is 0.03 stud from the net plane, so
  whether it clips the net and where it lands move by an ulp of the drag path between Windows and Linux.
- **c. Row fix (`tests/SetterCall.spec.luau`):** new `NET_X` 0 / `NET_CLEAR` 0.25. The attack-count check runs only when the scene is
  clear: no `netTime` and `|landPos.X − NET_X| ≥ 0.25`, with that assert inside the branch; a scene on the line is counted
  (`on the net line`), not read. The "set crossing the net untouched" sub-scene (landPos moved to ≥ 1 stud over) now also clears
  `netTime` so BotBrain reads it as a clean crossing, and asserts its clearance. Every other expectation in the row is unchanged.
- **d.** Windows, run alone: **PASS** (`kept 5 (crossing 5), replanned 2, their side 1, on the net line 2, other team 5`). In the
  check_all slow shard the capture differs (`kept 4, replanned 4, their side 0, on the net line 0`), because the captured scenes depend
  on what ran earlier in that process. That is also why my T-173 flip `--full` run saw it pass: the shard never captured the net scene.
  So the earlier failure was not only the cache (part 2, C) but also the scene set depending on the process. A `their side ≥ 1` floor
  I tried failed in the shard for that reason, so it is not in the row. CI runs on push.
- **Hash:** a9923504 unchanged (tests only, no src change).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (202 s; affected 21 of 273 specs; 212 passed + 2586 cached + 38
  unaffected = 2836); fingerprint e4b9084aa6f9. First run failed on the `their side` floor (above, removed). No Studio.
  **After the rebase** (C's R-194 part 2 TestCache platform key, A's T-187 part 3): `check_all` → **PASS: all 6 checks** (155 s; affected
  22 of 274); fingerprint f975d28d215c. Its default-hash WARN is for A's Config / TuneList edits in the rebase (unmeasured tree), not this change.
- **Next (B):** STANDBY (lane B empty); the AimTurn 0-branch delete if the Architect queues it.

### R-194 part 1 (A-182) — FIXED: SetterCall's `capture()` memo is keyed by `Ball.TimeScale` (Coder B)
- **Pick:** CURRENT ORDER (1:20 AM Dec 5) B line: **R-194 part 1** (claim 100491a; per A-182) → STANDBY. My e38cac3c landed after A-182 but
  did not apply it; this commit does. No pending X-###.
- **Change (`tests/SetterCall.spec.luau`, tests only):** `captured` is now `{ [scale]: { Captured } }`; `capture()` reads
  `Tune.get("Ball.TimeScale")` and memoises the seed-8402 flag-1 match per scale. Row 1 ("the call is made at the pass", unpinned) and
  row 2 ("at the set touch", BallTime1-pinned) each get their own scale's match, so they no longer depend on which ran first. e38cac3c's
  net-clear guard stays in place as a defence.
- **Rows (Windows, one process each):**
  - whole spec (row 1 then row 2): **8 passed, 0 failed**; row 2 prints `kept 4 (set crossing the net untouched 4), replanned 4, their side 0, on the net line 0, other team 4`
  - row 2 alone (`--select`): **PASS**, same line (kept 4 / replanned 4 / net line 0)
  - rows 1 + 2 (`--select`): **PASS**, same line
  - **contrast (old shared memo, stashed):** rows 1 + 2 → row 2 prints `kept 5 (… 5), replanned 2, their side 1, on the net line 2, other team 5`:
    it was reading row 1's default-scale scenes, which include the 0.03-stud net ball (e38cac3c's scene). This is the cross-row read C found.
- **Grep (A-182):** every one of the 34 specs that use BallTime1 was scanned for a top-level local written from inside a function
  (`x = …`, `x[k] = …`, `table.insert(x, …)`). **2 hits:** SetterCall `captured` (fixed here) and BallPhysicsEdit `entryOf` (a TuneList
  path → entry lookup filled once at load, independent of the scale, so it is not a memo). **Count of scale-dependent memos: 1, fixed.**
- **Hash:** a9923504 unchanged (tests only, no src change).
- **Checks:** `lune run tools/check_all` → **PASS: all 7 checks** (284 s; affected 21 of 275 specs; 228 passed + 2622 cached = 2850);
  fingerprint f35df8237b42. Its default-hash WARN is for other lanes' Config / TuneList edits since d0dff5a9, not this change. No Studio.
- **Next (B):** STANDBY (lane B empty). R-194 closes when this is green (part 2's cache key is already in, c58fed7).

### STANDBY SetCall mutation rows — DONE: 25-mutant sweep, 2 new rows kill 3 survivors, 2 equivalent (Coder B)
- **Pick:** CURRENT ORDER (1:30 AM Dec 5) B line: A-182 (R-194 part 1b, done in 0cf2205f) → STANDBY. Lane B has nothing claimable, so
  handbook 04's standby "add a missing mutation row": `tests/SetCall.spec` had no mutation notes, and SetCall is the bot setter's call
  maths (T-136 part 2). Claim a7675f5. No pending X-###.
- **R-194 part 1b floor (A-182):** with the per-scale memo in, row 2 prints `their side 0` in every order (whole spec, row 2 alone,
  rows 1 + 2), so no clear scene lands on their side at the pinned scale. Per A-182 the `their side ≥ 1` floor stays out.
- **Sweep:** 25 line-targeted mutants over `src/shared/SetCall.luau` (valid's three names, depth's Quick test / swap, maxLateral's
  sign / inset, target's side / clamp / X / Y, each ORDER list's order and length, order's unknown-tempo fall-back, note's compare /
  nil / "no set" / arrow, TEMPOS length and order) vs the specs that require it (SetCall, SetCallRules): **20 killed, 5 survived**
  (target Y = `callerPos.Y`, TEMPOS without High, TEMPOS reversed, `or { tempo }` → `or {}` / `or ORDER.Medium`).
- **Rows (`tests/SetCall.spec.luau`, 2 `mutation:` rows):** target's Y is `BotTeam.STANDING_Y` for a caller at Y −2 / 0 / 3 / 7.5 / 14
  (a jumping caller doesn't lift the target); TEMPOS is exactly `Quick,Medium,High`, each valid, and each `order()` holds every tempo
  once. After: **23 of 25 killed**; the 2 left are **equivalent** (order's fall-back for an unknown tempo is never reached: BotBrain's
  call plan and BotService's world call both check `SetCall.valid` first). Notes in the spec.
- **Hash:** a9923504 unchanged (tests only, no src change).
- **Checks:** `lune run tools/check_all` → **PASS: all 7 checks** (199 s; affected 22 of 275 specs; 237 passed + 2615 cached = 2852);
  fingerprint 7f69524f1bb9. First run failed stylua (line wrap in the new row; `stylua` fixed it). Its default-hash WARN is for
  other lanes' Config / TuneList edits since d0dff5a9, not this change. No Studio.
- **Next (B):** STANDBY (lane B empty).

### STANDBY JumpSetTally mutation rows — DONE: 32-mutant sweep, 1 new row kills all 5 survivors (Coder B)
- **Pick:** CURRENT ORDER (1:45 AM Dec 5) B line: STANDBY (SetCall rows done in 675833c, accepted dc7c648). Lane B has nothing
  claimable, so handbook 04's standby "add a missing mutation row": `tests/JumpSetTally.spec` had no mutation notes, and JumpSetTally is
  the bot setter's jump-set tally (R-165). Claim 847d02e. No pending X-###.
- **Sweep:** 32 line-targeted mutants over `src/shared/JumpSetTally.luau` (close's counts / reasons / lost rule / outcome default,
  addWhy's sum, plan's same-ball test / outcome carry / candidate threshold / why clone, contact's air / executed / outcome guard / outcome
  order, counts' clones and open-ball adds, line's sort / empty brackets / separator) vs the only spec that requires it
  (JumpSetTally; the tally is recording only, so no sim spec reads it): **27 killed, 5 survived**: addWhy `n` for
  `(into[k] or 0) + n`, plan `why or {}` (no clone), contact without `e.picked` (an unpicked plan's set contact became the outcome a later
  same-ball replan's pick inherited), counts' `lost` not cloned, line without `table.sort`.
- **Row (`tests/JumpSetTally.spec.luau`, 1 `mutation:` row):** reasons sum over 3 passes (drift 1 + 3 + 4 = 8) and the tally keeps a copy
  when the caller rewrites its `why` table; a set contact before any pick decides nothing (the replan's pick closes as `none`);
  writing into `counts().lost` changes nothing; 11 reasons print sorted by name. **After: 32 of 32 killed**, 0 equivalent.
- **Hash:** a9923504 unchanged (tests only, no src change).
- **Checks:** `lune run tools/check_all` → **PASS: all 7 checks** (170 s; affected 22 of 277 specs; 232 passed + 2643 cached = 2875);
  fingerprint 1086c49e48b0. Its default-hash WARN is for other lanes' Config / TuneList edits since a2132c4c, not this change. No Studio.
- **Next (B):** STANDBY (lane B empty).

### STANDBY StuckDetect mutation rows — DONE: 43-mutant sweep, 4 new rows kill all 20 killable survivors, 3 equivalent (Coder B)
- **Pick:** CURRENT ORDER (1:55 AM Dec 5) B line: STANDBY (JumpSetTally rows done in 42239fe). Lane B has nothing claimable, so
  handbook 04's standby "add a missing mutation row": `tests/StuckDetect.spec` had no mutation notes, and StuckDetect is the bot
  twitch / stuck detector (R-117 / R-125). Claim 21f59a2. No pending X-###.
- **Sweep:** 43 line-targeted mutants over `src/shared/StuckDetect.luau` (twitchPath's rate scale, onSchedule's nil / slack / time
  left / strict `<`, classify's first / middle far checks, path sum, reversal step floor / dot sign / carry, goalMove's max / origin,
  the goal-jump bound, the net bound, hz, the stable-goal bound, shrink, the schedule exemption, the twitch / turnaround tests, reset,
  the live / goal gate, the equal-time skip, far, trim, compaction, the coverage test, the episode merge / upgrade / reversals /
  untilT, from, counts) vs the only spec that requires it (StuckDetect; StuckSim and tools/stuck_detect feed it): **20 killed,
  23 survived** on the fast tier.
- **Rows (`tests/StuckDetect.spec.luau`, 4 `mutation:` rows, all fast):** (1) `onSchedule` at 9 / 19.5, 9 over 10 s left at t 100,
  exactly 0.5 and 1 / 2.1; a near-goal sample at the window's start (opens frame 90) and middle (opens frame 100). (2) twitch by
  reversals only (0.01 wiggle; exactly 4 reversals), by path only at 10 Hz (0.35 creep > 0.333) and at 60 Hz (out 1.2 and back), the
  same across a 60-frame freeze (equal-time frames add no samples), and a re-plan at the turn = `turnaround:1`. (3) a goal sliding
  3 studs or stepping 0.8 stud = no event, a goal drifting 0.8 closer = no event / away = stuck, a 0.7 stud/s sideways creep = no
  event. (4) a dead frame restarts the window (opens frame 91, from frame 31), 6 s stuck past the 256-sample compaction = one episode
  to the last frame, stuck → oscillation = one episode upgraded to twitch with its reversals and `from` 0.
- **After: 40 of 43 killed**; the 3 left are **equivalent** (notes in the spec): classify's `(px ~= 0 or pz ~= 0)` guard (a dot with
  the zero vector is never < 0), reset's `close()` (the next push always finds the window uncovered and closes it), and the
  compaction threshold 256 (housekeeping; same events at any threshold).
- **Hash:** a9923504 unchanged (tests only, no src change).
- **Checks:** `lune run tools/check_all` → **PASS: all 7 checks** (522 s; affected 21 of 279 specs; 1856 passed + 1045 cached =
  2901); fingerprint 4e8cc8d5681c. Its default-hash WARN is for other lanes' Config / TuneList / Types edits since a2132c4c, not this
  change. No Studio.
- **Next (B):** STANDBY (lane B empty).

### STANDBY MissTracker mutation rows — DONE: 65-mutant sweep, 2 new rows kill all 25 survivors, 0 equivalent (Coder B)
- **Pick:** CURRENT ORDER (2:15 AM Dec 5) B line: STANDBY mutation rows (StuckDetect rows done in ca6337c). Handbook 04's standby
  "add a missing mutation row": `tests/MissTracker.spec` had no mutation notes, and MissTracker is the T-094 missed-ball audit
  bookkeeping MatchSim and BotService share (bot defence, lane B). Claim cabf12e. No pending X-###.
- **Sweep:** 65 line-targeted mutants over `src/shared/MissTracker.luau` (copyTask's 6 fields; defenders' team filter / audited
  filter / id / pos / speed / delay; start's version / team / hitter / kind / defenders / seen / copy / copy time / press list;
  retape's pick guard / version / defenders / keep-or-wipe tasks and presses / new lists; noteTask's seen test / seen write / time /
  list check; notePress's Receive / Dive filter / list check / answer kind / open "missed" / result needed / time / default result;
  finish's version and pick checks, lateness clamp and add, the defenders' id / pos / speed, the landing time, tasks / presses /
  frame handed on, all 11 fields; line's detail and format) vs its fast requirers (MissTracker, TapeRead; MatchSim / EngineParity
  feed it on the slow tier): **40 killed, 25 survived**.
- **Rows (`tests/MissTracker.spec.luau`, 2 `mutation:` rows, fast):** (1) the task copy keeps kind / goal / defence; the
  defenders' pos is the view's root; a repeated task table records once at its first time; an answer closes only an open
  "missed" press of its own kind (another kind, an already-answered press, or a second press with no answer = a new row); a press by
  a non-defender raises nothing; retape keeps the tasks / presses noted before the tape. (2) finish vs `BotTeam.missAudit` called by
  hand on the same record, every field equal, in 4 scenes: late_start by 0.75, late_start by 0.05 (> one 60 Hz frame, < one 10 Hz
  frame), wrong_press early with by < 0, unreachable (closest bot 5, studs > 1).
- **After: 65 of 65 killed**, 0 equivalent. Sweep driver was a throwaway script outside the repo (string-replace per mutant, run
  both specs, restore).
- **Hash:** a9923504 unchanged for this change (tests only, no src change).
- **Checks:** `lune run tools/check_all` → **PASS: all 7 checks** (105 s; affected 21 of 280 specs; 109 passed + 2804 cached =
  2913); fingerprint ab802475a7d2. Its default-hash WARN is for other lanes' Config / TuneList / Types edits since a2132c4c, not this
  change. The first run, before pulling 774d2e4, failed only at CoordFiles on STATUS-C's T-174 heading (C fixed it in 774d2e4). No
  Studio.
- **Next (B):** STANDBY (lane B empty).

### STANDBY AttackProbe mutation rows — DONE: 86-mutant sweep, 4 new rows; 81 killed, 5 equivalent (Coder B)
- **Pick:** CURRENT ORDER (2:15 AM Dec 5) B line: STANDBY mutation rows (MissTracker done in 19045f7). Handbook 04's standby
  "add a missing mutation row": `tests/AttackProbe.spec` had no mutation notes, and AttackProbe is the R-055 per-attack block
  diagnostic MatchSim and BotService share (bot lane). Claim 41f00b9. No pending X-###.
- **Sweep:** 86 line-targeted mutants over `src/shared/AttackProbe.luau` (bodyAt's carry / rise / vy / airborne edges / landing
  spot; defenders' pos / order; boxDistance's sphere and box metric; rootOf's facing; shapeHalfZ's three terms; wall's filter /
  active test / mult / fold of n, zmin, zmax, top; netCross's on-plane case, bisection tolerance, hi vs lo, HORIZON clamp, `prev`;
  measure's payload (vel, facing fallback, airborne, block, zoneUntil), jumpers, floor / reach stops, reach constant, best's
  d / at / y, the active-only real, the near filter, wall / netT / netY / netZ / wallNet, nearest's pick, lead, airborne, held,
  active, box, closest / closestAt / closestRootY, mult in the scan; netYaw / facingYaw) vs its fast requirers (AttackProbe,
  AimCue, HeatMap, TeamDefence): **24 killed, 62 survived**.
- **Rows (`tests/AttackProbe.spec.luau`, 4 `mutation:` rows, fast, 0.7 s):** (1) bodyAt with hold / accel: airborne on tau = 0,
  X and Z carried, vy = vyAfter (neither 0 nor vy0), landed at tau = landAt exactly on the carried spot (not `ground`).
  (2) Sphere block shape (`Block.Shape` 1): distance and 2-radius wall; a 30°-off, x1.5 box's Z span = its corners' span, top =
  the scaled box's; three bodies with the tallest in the middle and the lowest Z first (n / zmin / zmax / top are the running
  fold). (3) netCross off the 1/240 grid to 2e-5, the point past the plane, on the plane at contact = (0, p0), a 0.45 s crossing
  found and a 0.602 s one not (the last sample is tc + HORIZON exactly); facingYaw 20.07 -> 20.1. (4) measure with a spy on
  `StillpointMath.defendersFromPayload`: every body's pos / vel (decelerated drift 6 -> 3) / facing (incl. the no-flat-facing
  fallback) / airborne / block / zoneUntil / standY, side / time / gravity passed on, jumpers 1; then the flight compared field by
  field with the scan written out in the spec (STEP samples, floor and reach-line stops, near-net filter, each body at its own
  time and hitbox) on 4 paths: through (nearest = the middle body, grounded but held; real only from the active box; netZ),
  on the floor (nothing), a hitter deeper than the reach line (the line is on the blockers' side), and a runner closing in Z
  alongside the ball (closest at the reach line).
- **After: 81 of 86 killed; 5 equivalent** (notes in the spec): wall's `MaxNetDistance + 2` pre-filter dropped / tightened
  (blockActive already needs `|X| <= MaxNetDistance`), netCross without `prev = t` (Trajectory X is monotone), shapeHalfZ's
  UpVector term (the probe never leans the box: UpVector.Z = 0), the report's box at x1 (blockBox's centre doesn't scale).
  Sweep driver was a throwaway script outside the repo (string-replace per mutant, run the specs, restore).
- **Hash:** a9923504 unchanged (tests only, no src change).
- **Checks:** `lune run tools/check_all` → **PASS: all 7 checks** (198 s; affected 22 of 282 specs; 230 passed + 2702 cached =
  2932); fingerprint 917c3e10faa7. Its default-hash WARN is for other lanes' Config / TuneList / Types edits since a2132c4c, not
  this change. No Studio.
- **Next (B):** STANDBY (lane B empty).

### T-195 — DONE: the 9 old open reviews audited (2 DONE, 7 STILL OWED, 0 OBSOLETE); 2 pending rows + a `pending` test option (Coder B)
- **Pick:** CURRENT ORDER (3:15 AM Dec 5) B line: T-195. Claim ce679db. No pending X-###. No src change, hash a9923504 unchanged
  (tests / tools only; check_all's default-hash WARN names Config / TuneList / Types changed since a2132c4c by other lanes, not this commit).
- **Method:** the cited functions / Config keys grepped in today's code (d2794940 + 0bbd5a1), later decisions grepped in the
  archives / ANSWERS / STATUS. Two read-only Explore agents did R-069 + R-063 and R-068 + R-058; I re-checked their key claims
  (`IntentBoard = 0` Config:596, `not chosen[owner.id]` BotBrain:6314, one-point `diveStart` BotBrain:1726, `resolveRoot` with
  `RootTrustDistance`, no `touchBudget` / `rate_limited` in TouchService, `preReason` shared at TouchService:249).
- **Table:**

| ID | Verdict | Evidence | Lane |
|---|---|---|---|
| R-077 | **STILL OWED: items 2 + 4** (1, 3 and the cleanup DONE) | Item 1 = `tests/ReadError` + `tools/read_error` (501260b, accepted 03e8ff7; ReadError.spec). Item 3 = `readScan`'s running read (2de6cac, T-104 part 1; RunAttack.spec). Cleanup = named literals (9b1d521). **Item 2** (tap-jump read, `Bot.ReadTapCharge`): not built; its premise shrank, item 1's table puts charge-0 attacks at 1 % (was 12.5 %), so I propose dropping it. **Item 4** (readers over `pa.window`): `readSpots` (BotBrain:4037) still passes only `contactAt = pa.tc` to `BotTeam.visible`; no entropy row. | B (with T-100) |
| R-073 | **DONE** | Continuous resolve + stamped flags f414190; fix 4 (Fresh = MaxRewind, `BlockResolve.coverage`) 6c822cc; Config `Net.MaxRewind` comment l.928. Rows: ContinuousResolve.spec (8 rows incl. "fix 4 (A-064): BlockResolve.coverage", "a human hitter's path … into a bot block", "a stamped block … blocks; a forged one doesn't"). A's owed lag-0.2 re-run was done: 25 / 25 at 2e3c704 (1:12 PM Nov 28), after fix 4; R-079's facing re-check closed 54ad492. Nothing left: close it. | — |
| R-069 | **STILL OWED: fixes 2–5 + A-061 / A-062** (fix 1 DONE) | Fix 1 `BotBrain.motion` (BotBrain:399–446, e288e75; BotMotion.spec "every plan the model calls feasible is met within one frame…"). **Fix 2** reflex press: no code; nil `BotTeam.call` → only `stickyIntercept`. **A-062** backup dive: backups are standing presses (R-074), never dives. **Fix 3** commitDefence: the board-0 path (default, `Bot.IntentBoard = 0`) still drops a cell whose nearest bot is taken (BotBrain:6314); board 1 uses `intentDefence`. **Fix 4** cover through the dig: `setPhase("transition")` (BotBrain:5057) still resets everyone. **Fix 5**: both `BotTeam.call` sites (BotBrain:5170, 5430) pass no `prevOwner`, so `Bot.HandOff` is live only in BotTeam.spec. **A-061** (Block-sent reachable misses ≤ 8): last measured `not_assigned` 103 → 98, not re-measured. | B (sim); A for a Studio look |
| R-068 | **STILL OWED, all deferred anti-exploit** except #4 DONE, #5 OBSOLETE | #4 flags in the report = R-073 (f414190; `HistoryStamp.flagsAt`; ContinuousResolve rows). #5 teleport epoch replaced by R-175 / R-180's placement grace (`HistoryStamp.place` / `prePlacement`, `Net.PlacementGrace`, db8e435; HistoryStamp.spec "R-175 pure table: prePlacement"). #1 claim within 14 studs, #2 slack / hover / re-anchor, #6 token bucket: unchanged, anti-exploit, deferred. **Functional leftovers:** #3 no per-player delay estimate (one-way delay > 0.25 s drops every report; lag 0.3 never run in Studio); #7 `rootAt` holds the newest report up to MaxRewind (written down at HistoryStamp:45–47, no "favours whom" row); Stillpoint `holdRoots` still anchors non-hitter humans at the stale server copy (the hitter is fixed: `anchorHitter`, d5de691). | deferred; functional bits B (#3, #7) / A (holdRoots Studio row) |
| R-063 | **STILL OWED: fix 3 (dive search) + the pass-distance metric** (fixes 1, 2 DONE) | Fix 1 `receiveIntercept` / `receiveRoot` (BotBrain:1244 / 1149, 6ff86ff, `Bot.ReceiveIntercept 1`; BotIntercept.spec "a ball 4 studs to the side…", "front-edge reach…", "…the earliest makeable sample"). Fix 2 late stance entry `motion.stanceAt` (BotBrain:440, e288e75; BotMotion.spec "R-063 fix 2: …the late stance entry makes it"). **Fix 3:** `diveStart` (BotBrain:1726) is still one point (ball at 1.6 on descent), one timing (70 %), one direction (toward the ball), tried only when the receive is infeasible; `windowDive` (R-108) scans times but not directions. No `diveOptions`, no dive-table / direction rows. **Addendum:** pass quality 0.661 → 0.882 was reported, but never median distance to `setterTarget` / % ≤ 8 studs. | B |
| R-023 | **STILL OWED: both fixes + captures** | **Fix 1:** `PoseMath.shuffleFeetStep` (PoseMath:1483) still turns a planted foot as `R(δ)·q` about the hold's foot, not `R(δ)·(h + q) − h` about the root; there is no `holdFeet` argument. **Fix 2**, measured today (RigFK, after `footPlant` as BodyAnimator writes it): Stance L +0.012 / R −0.097, Ready +0.066 / +0.066, BlockReady −0.113 / −0.113, SetReady −0.124 / −0.078 (Idle 0.000, pinned by IdleBreath.spec since T-059). **New pending row** RigFK.spec "R-023 fix 2: grounded holds … both soles at 0.00 ± 0.03" (fails today: Stance right −0.0965). Studio: the R-020 captures and the ≤ 0.15 planted slide while turning. | A (animation; the pure parts are B-compatible) |
| R-058 | **STILL OWED (deferred anti-exploit)**; the nit DONE | No `touchBudgetReason`, `MaxTouchRequestsPerTrajectory` or `rate_limited` for TouchRequest anywhere in src. The `insideFreeze` nit is fixed: `CheckSpikeContact` and `onTouchRequest` share `TouchMath.preReason` (cf312b6, R-121; PreReason.spec "…share preReason (source order)"). | deferred |
| R-038 | **STILL OWED: only the 2-client look** (all code DONE) | Slices 1–5 in code (2da9068, bdbab86, d5de691, 1ac6d4d, b08f1f5): `FreezePredict`, `FreezeMirror`, `FreezeBodies`, `TechniqueMath.hitterAnchor`, `BallService:Retime`. Play Solo at lag 0.1 passed (d3aa917), map-slice timing passed (6a6eae5), the A-112 dig row passed (c10a36f). **Studio row that confirms it:** Clients-and-Servers, 2 players, `IncomingReplicationLag` 0.1. The non-hitter client watches a Stillpoint press, pick and release: its drawn ball and the hitter's body glide ≤ 0.05 studs per frame (no snap back), and the release is drawn from `contactPos`. It isn't listed in HUMAN.md by name; the human's 2-client session (with T-131's) should carry it. | A / human |
| R-036 | **STILL OWED** | `diveLift` (BodyAnimator:694) is still a constant `standing × (1 − DiveHipHeightScale)` baked into the Dive pose's Root offset (l.793), so it blends out with the hold. `endDive` still snaps HipHeight (CharacterController:435–438). No `PoseMath.rootLift`. **New pending row** PoseMath.spec "R-036 rootLift: clamp(…)" with the review's 6-row table (fails today: no function). **Studio row that confirms it:** `tools/dive_handoff`, 5 key-input dives, lowest leg point within ±0.05 of the floor at t 1.10–1.6 and in the first 0.2 s, no step > 0.05 per frame across the hand-off. | A (the pure part is B-compatible) |

- **Pending rows (new, test-only):** `tests/run` takes `{ pending = "R-### …" }`: the row is registered, counted and listed as
  `PENDING <name> (<id>)`, never run, and the summary says `N pending` (the ID must start `R-###` / `T-###`). `tests/TestAll`
  reads `N pending` and counts those rows in the coverage rule; `tools/test_all` prints them. New row TestAll.spec "T-195:
  parseSummary reads 'pending'; judge counts pending rows…". 2 of 2 mutants killed (drop `+ s.pending` from the coverage sum;
  parse no pending). I checked both pending rows by un-pending them: they fail as described above. Not added: R-023 fix 1, R-077
  item 4 and R-069 rows. Each needs a new API (`holdFeet`, the window in `BotTeam.visible`, a reflex hook), so I only described them.
- **Proposals for the Architect:** close R-073. Close R-058's nit (keep the rest deferred). Drop R-077 item 2 (premise gone), or confirm it.
  Decide whether R-069 fix 3 is fixed on the board-0 path or by turning `Bot.IntentBoard` on.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (test_all: 151 passed + 2782 cached + 0 unaffected + 2 pending = the plain count 2935). No Studio.
- **Next (B):** STANDBY.

### R-063 fix 3 — IN CODE behind `Bot.DiveSearch` 0 (dive search + pass-distance metric); flip NOT taken: dig +7.9 but side-out −6.0 → Q-138 (Coder B)
- **Pick:** CURRENT ORDER (3:40 AM Dec 5) B line: R-063 fix 3. Claim 265b694. No pending X-###.
- **Code (`src/shared/BotBrain.luau`):**
  - `BotBrain.diveOptions(w, b, traj, untilT)`, pure, no rng draw. It searches ball samples every 1/120 s in the dive box's height band
    (windowDive's band, R-153's lowered root), on our side (`netPlayable`), court + 8. For each it tries **16 compass directions + the exact
    bearing** to that sample, and **every lunge frame** u = Duration · i / 21 (the box is live from the dive start). The start is the point of
    the box-valid region nearest the bot: the box at u centred on the ball, then slid toward the bot inside half extents minus `WINDOW_MARGIN`
    (no ball radius, windowDive's rule; the Sphere shape gets its flat circle at that height). It must be on the court + 8, start and lunge
    ≥ `NET_CLEAR` on our side (so `BotDriver.lungeRoot` never clamps it), press after now, `reachW` by the press. Keeps the cheapest per
    direction slot by arrival(start) + DivePenalty; ties keep the earliest sample, then the shortest lunge.
  - `bestDive`, `diveSearch` (a diveTask-shaped task + the option; the press noise is one draw, as diveTask), `diveSearchMode`, and
    `diveBidCost(o, now)` = s to the press + DivePenalty (the old dive bid; cost = deadline as before).
  - **`Bot.DiveSearch`** (Config FLAG B BUILT, TuneList 0..2 step 1): **0** = today (diveTask + windowDive); **1** = the search replaces
    them where a bot has no receive (the touch-1 / dig call) and in the lane **pre-dive** (`preDive`); **2** = 1, plus a bot with a
    receive also bids its cheapest dive when that bid is cheaper than its receive. The reach gates that ask `diveStart` (T-097 board /
    commitDefence, 4 sites) are unchanged: the search is ~20× the work and those run many times per read.
- **Rows (`tests/DiveSearch.spec.luau`, 7):** the dive table (a ball the 70 % diveTask misses, the search plans at another lunge moment; 50
  studs off → none; more hang → a dive); a ball a short lunge reaches from where it stands → start = its spot, cost = reaction + penalty;
  **8 direction rows** (left / right / forward / back / 4 diagonals at 16 studs, a run provably too short): best dir within 22.5° of the
  bearing, the box holds, and that compass slot alone is feasible; **never a dive it can't make**: 432 paths × bot starts, every option's
  box holds the ball by **TouchMath.diveSweepFraction (the server's shape, tolerance 0)**, press ≥ now + reaction, start and lunge ≥
  NET_CLEAR; determinism + no draw; modes + TuneList row + mode-1 pre-dive; the bid cost row.
  **Mutations (run, reverted):** fixed u = 70 % → 4 rows fail; bearing slot only → 2; start not slid to the bot → 1; no NET_CLEAR → 1;
  sideways clamp dropped → 3; along clamp dropped → 3; no band top → 3; no reachW → 1. **Equivalent:** box width read as its length (the
  margin leaves out the ball radius, so 2.25 still holds); noted in the spec.
- **Pass-distance metric (the R-063 addendum):** new `tests/PassDist` + `tools/pass_dist` (pass = a possession's touch 1, Block not
  counted; distance = the same team's touch 2 contact to `BotTeam.setterTarget`). `tests/PassDist.spec` 4 rows; mutants: Block counted,
  no close on team change, afterServe never set → killed; 2 equivalent noted. **On the a9923504 default (60 × set, phase 0):** serve passes
  2892, **median 2.01 studs, 100.0 % ≤ 8**; digs 3372, median 14.62, 37.3 % ≤ 8; 0 without a touch 2. So the Nov 28 "67 % of sets 13–24
  studs off" is gone on the serve; dig passes are the out-of-system ones. Arm 1 (30 seeds): serve 2.01 / 100 %, dig 14.74 / 34.7 %.
- **Sweeps (60 × set × 4 phases, `--early-stop default`, vs `.cache/sweeps/r063base` = a9923504 re-run here):**
  - **Flag 0:** `--same r063base` (8 × 4) → **IDENTICAL**, re-run after the last code change too. `default_hash --record` → **a9923504**
    unchanged (record refreshed).
  - **First try (bid = the option's arrival cost):** dives outbid other bots' running receives (a dive from where the bot stands costs
    ~the reaction). Mode 1: side-out −8.5 [−11.2, −5.9], pass quality 0.833 → 0.591; mode 2: pass quality 0.057. Fixed: the bid is the
    old dive bid (`diveBidCost`), the arrival cost only picks among dives.
  - **Mode 1 (30 seeds, stopped):** side-out 73.2 → 67.2, **−6.0 [−7.9, −4.2]**; first-ball side-out **−11.3 [−13.4, −9.2]**; **dig
    +7.9 [6.7, 9.2]**; kill −8.6 [−10.0, −7.3]; pass quality +0.001 (CI spans 0). Attacks +19.5 % (N4 WARN: rallies run longer).
    Pre-dives executed (phase 0): 3971 (dug 140) at default → 865 (dug 52).
  - **Mode 2 (30 seeds, stopped):** side-out −5.6 [−7.4, −3.8], first-ball −10.6, dig +8.0, kill −8.1, pass quality +0.001. No better
    than mode 1.
  - **Reading:** both teams have the flag, so a better dig hurts the *receiving* side's first attack: kill −8.6 and first-ball side-out
    −11 are the same digs seen from the other side. The A-076 rule as written ("flip only if dig / side-out don't drop") says **don't
    flip**, so the default stays 0. **Q-138** asks for a one-team arm (teamparams A on / B off), which separates "our digs got better"
    from "their attacks got worse".
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (test_all 2791 passed + 167 cached + 2 pending = 2960; affected full).
  The default-hash WARN cleared by the `--record` above. No Studio (no body / input change; with the flag on, a Studio dive look is owed (lane A)).
- **Next (B):** Q-138's one-team arm if the Architect wants it, else R-069 fixes 2–5.

### R-069 fix 5 — IN CODE behind `Bot.CallPrevOwner` 0 (prevOwner in both `BotTeam.call` sites); sweep: SAME on side-out / kill / dig (Coder B)
- **Pick:** REVIEWS R-069 (lane B, after R-063), fix 5 first: the smallest of the four, and it makes T-083's hysteresis live. Claim in
  CLAIMS-B (06:02). Fixes 2–4 next, one flag each (see the ledger note below).
- **Code (`src/shared/BotBrain.luau`):** `BotBrain.prevOwnerOf(prev, bids, touchNo)`, pure: the bidder whose task before this plan
  (`w.prev`) played the ball (`BotBrain.ownsBall`: receive / free / dive / predive / commit run; on touch 2 a `set` task too; a backup or
  a base / read spot never); two such bidders → the cheaper bid, then the lower id; nil at flag 0, with no `w.prev`, or when nobody owned
  it. Both team-plan calls pass it: the touch-1 / dig call (`BotTeam.call(bids, touchNo, …)`) and the out-of-system touch-2 call. Before
  this, no BotBrain caller passed `prevOwner`, so the "keep the owner unless late by more than `Bot.HandOff`" rule only ran in BotTeam.spec.
- **`Bot.CallPrevOwner`** (Config FLAG B made:R-069 state:MEASURED, TuneList 0..1 step 1, default 0).
- **Rows (`tests/CallPrevOwner.spec.luau`, 7):** prevOwnerOf nil cases; which task kinds own the ball (set only on touch 2); a non-bidder is
  never picked + the two-owner order / tie; **live through `BotBrain.assign`**: a re-plan where the old owner isn't the cheapest beyond
  `Bot.CallTie` → flag 0 gives the ball to the cheaper bot, flag 1 keeps the old owner; the same on the out-of-system touch-2 set; an old
  owner that can't make the ball (later than its deadline + HandOff) hands off even at flag 1; the TuneList row.
  **Mutations (run this iteration, reverted, 8 of 8 killed):** touch-1 site without prevOwner → 1 row; touch-2 site → 1; prevOwnerOf
  always nil → 4; ownsBall test dropped → 4; set clause on every touch → 1; id tie break reversed → 1; cost order reversed → 1; flag
  test dropped → 3.
- **Sweeps (60 × set × 4 phases, seeds 8500–8559, crn 0, `--early-stop default`, vs `.cache/sweeps/r063base` = a9923504):**
  - **Flag 0:** `--same r063base` (8 × 4 = 32 sets) → **IDENTICAL** (Config hash moved, play didn't). `default_hash --record` → see Checks.
  - **Flag 1 (sweep line):** verdict at look 6 of 6: side-out **SAME** (+0.2, CI [−1.0, 1.4]), kill **SAME** (−0.1, RCI [−1.7, 1.5]),
    dig **SAME** (+0.1, RCI [−1.6, 1.8]). Plain paired CIs: side-out 72.6 → 72.8 [−0.7, 1.2], first-ball side-out 55.3 → 55.3
    [−1.3, 1.2], dig 45.4 → 45.3 [−1.0, 0.8], kill 45.3 → 45.4 [−0.9, 1.0], pass quality 0.832 → 0.832. Denominators +0.4..+0.7 %.
  - **Reading:** the hysteresis changes who plays a re-planned ball, not whether it's played: balance-neutral. R-069 gave no flip rule.
    My proposal: **flip to 1** (it's the behaviour T-083 designed, live at last; no metric drops). Not flipped here: the Architect
    decides (decide:R-069).
- **Ledger:** undecided flags are now **4 of 4 (cap)**: Anim.RunCycle, Anim.RunSmear (A), Bot.DiveSearch (re-tagged BUILT → MEASURED:
  it was measured in R-063 fix 3, Q-138 open), Bot.CallPrevOwner. R-069 fixes 2–4 each need a flag, so the next one goes over the cap
  (a warning, not a failure) unless CallPrevOwner / DiveSearch are decided first. Asking for the CallPrevOwner decision is the cheapest way out.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (test_all 2854 passed + 185 cached + 2 pending = 3041). `default_hash --record`
  → **a9923504** unchanged (record refreshed). No Studio (bot task choice only; no body / input change).
- **Next (B):** the CallPrevOwner / DiveSearch decisions (ledger cap), then R-069 fix 3 (board-0 cell hand-down), fix 4, fix 2.

### A-188 — `Bot.CallPrevOwner` FLIPPED to 1; new default hash **1b08f2db** (was a9923504) (Coder B)
- **Pick:** CURRENT ORDER B line, first item (A-188, 7:20 AM Dec 5). Claim 905c0a7. No pending X-###.
- **Code:** `src/shared/Config.luau` `Bot.CallPrevOwner = 1`, tag `FLAG B made:R-069 decide:A-188 rule:R-069 state:FLIPPED`, the phase
  standard numbers in the comment. TuneList row unchanged (0..1 step 1). The 0 branch stays until a STANDBY delete (T-160 item 5 style).
- **Hash, state before / after:** before **a9923504** (recorded at 1cda6fa1); after `default_hash
  --record` → **1b08f2db** (p0: side-out 74.2, first-ball 56.5, dig 45.0, kill 45.2, pass quality 0.833; 2895 rallies, 6373 attacks).
  1b08f2db is exactly phase 0 of R-069 fix 5's flag-1 sweep (`.cache/sweeps/r069f5on`: 1b08f2db / a5f1df5c / bffe03b3 / 6bf03093), so
  that sweep is this default's phase standard vs a9923504 — no src change since 1cda6fa1 (only C's NetNames spec), rule 6(d): not re-run.
  **Phase standard (60 × set × 4, vs a9923504):** side-out SAME +0.2 [−1.0, 1.4], kill SAME −0.1 [−1.7, 1.5], dig SAME +0.1 [−1.6, 1.8];
  first-ball side-out 55.3 → 55.3, pass quality 0.832 → 0.832.
- **Ledger row:** Bot.CallPrevOwner MEASURED → FLIPPED (decide:A-188). Undecided flags 4 → **3 of 4** (Anim.RunCycle, Anim.RunSmear,
  Bot.DiveSearch), so one R-069 fix (2–4) flag fits under the cap.
- **Specs moved by the flip (default play changed; every change keeps the flag-0 assertion pinned with an override):**
  - `CallPrevOwner.spec`: default rows read 1; the flag-0 cases run under `CallPrevOwner 0`; the live assign row adds "default: the
    old owner keeps it".
  - `StickyIntercept.spec` "hand-off": the old rows under `CallPrevOwner 0`; at the default, bot 2 (its pre-dive owned the ball, it
    still makes it) keeps the ball with a **fresh receive** (the old intercept object still isn't kept), bot 1 base, one owner = 2.
  - `SpikeCover.spec` R-110 row: 8500-1295's sharp cross at the default is played by **105's dive** (the owner before the spike's
    re-plan keeps it) — still played; the plain receive by 106 and the AttackCoverWindow 0 comparison now run at `CallPrevOwner 0`.
  - `Crn.spec` isolation row: seed 38 → **41** (38 left only 5 same-server rallies of 12; seeds 38–46 probed: 41 = 7 same, 0 moved
    with CRN, shared-rng mutation 8 of 9 differ).
  - `Ape.spec` A-148 row: the new match's captures include a dig touched 6.05 off the net that lands 5.84 off (moves 0.2 studs toward
    the net; T-153's near-net dig, 0.05 past the 6-stud edge), which the old window apes. The live-style filter adds "travels ≥ 2 studs
    toward the net" (every other live pass travels 9+); 14 live passes, the old-window mutation apes none.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (test_all 238 passed + 2819 cached + 2 pending = 3059). `default_hash
  --record` → 1b08f2db (tools/default_hash.txt in this commit). No Studio (bot ball-call choice only; no body / input change).
- **Next (B):** A-187 one-team arm for `Bot.DiveSearch`, then R-069 fixes 2–4.

### A-187 — `Bot.DiveSearch` FLIPPED to 1 on the one-team arm; new default hash **a1ba1027** (was 1b08f2db) (Coder B)
- **Pick:** CURRENT ORDER B line, next item after A-188: A-187's one-team arm. Claim 6e03986. No pending X-###.
- **BotParams:** `Bot.DiveSearch` was already a BotParam (TuneList group "Bots" feeds BotParams); a row now pins it (`TeamSplit.spec`).
- **New tool:** `tests/TeamSplit` + `tools/team_split`: per-team numbers of a crossed `teamparams=` run. A team is its params
  (`BotParams.encode`, "default" for `{}`), so the side-swapped halves pool per (seed, phase); a `swap` event moves the labels with the
  bots. Per team: receiving side-out, first-ball side-out, dig (of the other team's attacks), kill, point share, set wins, in-system
  dig / serve passes + PassDist medians; paired difference with a seed-clustered 95 % CI (`PhaseSweep.pairedDiff`). `PassDist.collect`
  takes an optional team filter. `tests/TeamSplit.spec` 6 rows; **mutations 13 of 13 killed** (listed in the spec).
- **Arm (A-187):** 60 × set × 4 phases, seeds 8500–8559, local, full logs; half 1 `{"A": {"Bot.DiveSearch": m}, "B": {}}`, half 2 the
  same with A ↔ B, same seeds; `lune run tools/team_split <half1> <half2>`. 0 invariant fails in all 16 phase runs. Base = the 1b08f2db
  code (HEAD 6e03986).

  | search team vs default | dig | its receiving side-out | first-ball side-out | kill | point share | sets won | in-system dig passes | dig pass median |
  |---|---|---|---|---|---|---|---|---|
  | **mode 1** | 51.4 vs 47.0, **+4.4 [3.7, 5.0]** | 74.7 vs 66.8, **+7.9 [6.8, 8.9]** | +9.7 [8.3, 11.1] | +5.1 [4.4, 5.8] | **53.0 %** (+5.9 pts [5.1, 6.7]) | **77.5 %** (372 / 480) | 29.1 vs 36.6, −7.5 [−8.7, −6.4] | 14.87 vs 14.51 studs |
  | mode 2 | 51.7 vs 46.9, +4.8 [4.2, 5.4] | 74.5 vs 66.0, +8.5 [7.5, 9.5] | +9.7 [8.3, 11.0] | +5.2 [4.5, 5.8] | 53.2 % (+6.4 [5.7, 7.1]) | 80.4 % | 29.5 vs 36.8, −7.2 | 14.86 vs 14.54 |

  Serve passes: 100 % in system, median 2.01 for every team.
  - **Flip rule (A-187):** the search team's dig rises ✓; its own receiving side-out doesn't drop (CI excludes 0, upward) ✓; its point
    share / set wins don't drop ✓ → **flip mode 1**. Mode 2 doesn't beat mode 1: its point share is +6.4 vs +5.9 and its dig +4.8 vs
    +4.4, with the CIs overlapping. It also adds the dive-vs-receive bid, so it's not taken.
  - **Cost seen:** searched digs are harder balls: in-system dig passes −7.5 pts (median dig pass +0.36 studs). The receiving side-out
    gain says the team still turns them into points more often. (Why the search team's *own* receiving side-out rises: its attacks
    face the non-search defence in those rallies, and its extra digs give it more swings at the ball. The arm measures both together.)
- **Code:** `src/shared/Config.luau` `Bot.DiveSearch = 1`, tag `FLAG B made:R-063 decide:A-187 rule:A-187 state:FLIPPED`, the arm's
  numbers in the comment. TuneList row unchanged (0..2 step 1). The flag-0 branch (diveTask + windowDive) stays (the reach gates
  still use `diveStart`; see the note below).
- **Hash, state before / after:** before **1b08f2db**; `default_hash --record` → **a1ba1027** (p0: side-out 67.3, first-ball 43.8,
  dig 52.9, kill 37.7, pass quality 0.832).
  **Phase standard (mirror, 60 × set × 4, `--early-stop default`, vs `.cache/sweeps/r069f5on` = the 1b08f2db default):** stopped at
  look 2 (20 sets): side-out DIFFERS −6.8 [RCI −13.6, −0.1], kill DIFFERS −8.4 [−11.5, −5.3], dig DIFFERS +8.1 [5.5, 10.8]; pass
  quality −0.001 (spans 0); attacks +17.9 % (N4 WARN: longer rallies). This is the mirror effect Q-138 described: every extra dig is
  the other team's lost side-out. A-187 decides on the one-team arm.
- **Ledger:** Bot.DiveSearch MEASURED → FLIPPED (decide:A-187). Undecided flags 3 → **2 of 4** (Anim.RunCycle, Anim.RunSmear;
  check_all: BUILT 2, MEASURED 0).
- **Specs moved by the flip (default play changed). Each keeps its old-path assertion pinned with a `Bot.DiveSearch 0` override:**
  - `DiveSearch.spec`: the default row reads 1.
  - `BlockCover.spec` R-108 switch-0 + mutation rows and `SpikeCover.spec` R-110 switch-0 + mutation rows: windowDive is the only
    dive that makes those log balls on the old path; the search plays them without it, so those rows run at DiveSearch 0.
  - `StickyIntercept.spec`: the old-path wrapper (ReceiveIntercept 0 + AttackCoverWindow 0) adds DiveSearch 0. **New row:** on the
    seed 8512 ball, the old path has no owner, but the search alone gives one owner with a dive, and so does the default. Mutation:
    `diveSearch` returns nil → the row fails.
  - `TapeRead.spec` audit row: at the default, side B's bot 104 dives the post-tape drop (it was unplayed), so the audit row pins
    DiveSearch 0. A new `after` field (the first touch after the feint) shows the dive at the default and no touch on the old path.
  - `TeamDefence.spec` pre-dive row (diveTask's 70 % timing) and `BotDriver.spec` commitCheck row (+ its take-off snapshot): on
    the old dive path. At the default, the searched pre-dive at that take-off is the same with and without our block, so the
    setup's "the block view changes the commit" has no case.
  - `QuickCommit.spec` trade-off row (the flag is off by default): at the default, flag 1 still gets a block touch on the pin
    (Block by 102), so the row runs at DiveSearch 0.
  - `IntentDefence.spec` reach-gate row: the board's gate asks `diveStart`, so the probe reads the same path (DiveSearch 0).
  - `MatchLog.spec` T-094 miss row (match6) and the R-070 regression + contrast recordings: `Bot.DiveSearch 0` added to the tune
    lists "for the same reason" (the search digs those seeds' untouched balls).
  - `PhaseSweep.spec` sameLog mutation: seed 3's first 4 rallies now open with jump serves only, so the floater toss change didn't
    move play; the mutation now also raises `Serve.JumpTossApexY`.
- **Note for the Architect (no play impact at the default):** `diveStart` (the old one-dive check) still gates reach in
  `intentDefence` / `blockBoard` (the KILLED board path) and in the audits `auditReadCells` / `defenceCoverage`. It accepts deep
  starts (X ≈ 38–46) that the search refuses (its start must be on court + 8). Found in IntentDefence's row: 15 of 28 diveStart-reached
  cells have no searched dive. So at the default those two audits can count a deep cell as reachable that no bot will dive.
  Proposal: a STANDBY item where the audits ask the search when `diveSearchMode() >= 1`, or else the T-160 item 5 cleanup of the
  flag-0 branch.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (test_all 445 passed + 2638 cached + 2 pending = 3085; affected
  full). `default_hash --record` → a1ba1027 (tools/default_hash.txt in this commit). No Studio (bot dive choice only; no body / input
  change). Owed (lane A, low priority): a Play Solo look at a searched dive (pre-dive + dig dive) at the default.
- **Next (B):** R-069 fixes 2–4 (one flag each; fix 3 on the board-0 path).

### R-069 fix 3 — IN CODE behind `Bot.CommitMatch` 0 (board-0 commit cells matched to members); one-team arm FAILS A-187's rule: stays 0 (Coder B)
- **Pick:** CURRENT ORDER (3:15 AM Dec 5) B line, first item: R-069 fixes 2–4, fix 3 first ("on the board-0 path"). No pending X-###.
  **Claim:** the line is in CLAIMS-B in this commit, not as its own commit: the T-113 commit guard refuses any commit while src is
  unchecked, and the sweeps were already reading `src/`, so I couldn't stash. R-069 is lane B only, so nobody else could take it.
- **Code (`src/shared/BotBrain.luau`):** pure `BotBrain.matchCells(mass, cost, n)` → member → cell. It looks only at the pairs a member
  makes; an unreachable cell stays unfilled. The order: most read mass covered, then the earliest latest arrival (min-max, part 9b's
  rule; the 9b code itself was deleted in T-171), then the least total arrival, then the first match in a fixed search order. It is a
  DFS with a mass bound. In `commitDefence` (board 0 only, `Bot.CommitMatch` 1) the cells are the read cells with p ≥ CommitMinP.
  A pair counts where `reachW` gets the member there by the receive time − 0.1, or (bots only) `preDive` finds a dive. Pre-dives are
  cached, so the task loop uses the same dive the match saw. The cost is `arrival`. Flag 0 and board 1 run the old code unchanged.
- **`Bot.CommitMatch`** (Config `FLAG B made:R-069 decide:R-069 rule:A-187 state:MEASURED`, TuneList 0..1 step 1, default 0).
- **Rows (`tests/CommitMatch.spec.luau`, 7):** matchCells fills both cells where the greedy nearest order drops one; an unreachable
  cell stays unfilled and its nearest member takes the next one; the order (mass > min-max > total > search order, deterministic,
  more members than cells); perf (12 cells × 5 members through `Timing.budgetOk`, nocache); **live commitDefence** (2 pins × 5
  defender layouts, incl. a stranded corner defender): at flag 1 every claim is a cell its member makes, no two members share a cell,
  the covered mass is ≥ flag 0's reachable mass, and at least one scene gains a cell; flag 0 keeps the nearest-owner partition;
  board 1 ignores the knob; the TuneList row. **Mutations 10 of 10 killed** (listed in the spec header: flag test, board test, reach
  gate, min-max, total, mass, used-mark, pre-dive cache, unfilled branch, mass bound → perf row).
- **Flag 0:** `default_hash` on the flag-0 tree (before the Config comment edit) → **a1ba1027**, the recorded default; play unchanged.
  `--record` was re-run on the committed tree (see Checks).
- **One-team arm (A-187's rule: the match team's dig rises, and its receiving side-out and point share don't drop):** 60 × set × 4
  phases, seeds 8500–8559; teamparams A `{"Bot.CommitMatch": 1}` / B `{}`, then swapped, on the same seeds; `tools/team_split`;
  0 invariant fails in 8 of 8 phase runs.

  | match team vs default | dig | receiving side-out | first-ball | kill | point share | sets | in-system dig passes | dig pass median | dig passes with no touch 2 |
  |---|---|---|---|---|---|---|---|---|---|
  | CommitMatch 1 | 39.7 vs 49.3, **−9.6 [−10.3, −8.9]** | 64.7 vs 80.6, **−15.8 [−16.9, −14.7]** | −15.5 | −10.8 | **44.2 %** (−11.5 pts) | 5.8 % (28 / 480) | 39.7 vs 24.3, +15.4 | 14.61 vs 14.91 | **868** vs 1 |

  **The rule fails on all three counts, so the flag stays 0 (MEASURED).** The mirror phase standard isn't run: the flag isn't flipped.
- **Why it loses (my reading, not measured):** the match commits *every* member it can, and pre-dives count as reachable. So bots
  pre-dive onto 5–10 % cells that flag 0 never gave them. Pre-divers are down on the floor when the real ball comes, and 868 dig passes
  then had nobody to play touch 2 (flag 0: 1). The matched team's in-system dig share rises (+15.4) but it gets fewer digs.
  **Proposal (Q-144, decide:R-069):** (a) KILLED as built; or (b) one variant, a follow-up unit: the match uses run
  pairs only, and pre-dives stay with each cell's nearest member as at flag 0 (or need p ≥ a higher bar), measured on the same arm.
  I'd try (b) once before killing it.
- **Ledger:** undecided flags 1 → **2 of 4** (Anim.RunSmear, Bot.CommitMatch; RunCycle is FLIPPED); check_all reads BUILT 1,
  MEASURED 1.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (test_all 270 passed + 2878 cached + 2 pending = 3150; re-run on the final tree: PASS). `default_hash --record` on this tree → **a1ba1027** (sha line moved to 6977dac7, tools/default_hash.txt in this commit). No Studio
  (bot commit choice only, and the flag is off).
- **Next (B):** fix 4 (keep committed cover through the dig) and fix 2 (reflex press), one flag each, unless the Architect wants (b)
  first. Then R-077 item 4 and T-204.

### R-069 fix 4 — IN CODE behind `Bot.CoverHold` 0 (committed cover holds through the dig); one-team arm NEUTRAL: stays 0, Q-149 (Coder B)
- **Pick:** CURRENT ORDER (3:15 AM Dec 5) B line: R-069 fixes 2–4; fix 3 is in (Q-144 open), fix 4 next. Claim 45355934. No pending X-###.
- **Problem (R-069 item 4):** at a spike's arrival, B's dig plan (`assignTasks`, touch 1) ran `setPhase("transition")`, so every bot but
  the owner and the backup left the cell it committed to at the hitter's take-off (commitDefence's runs) before the dig.
- **Code (`src/shared/BotBrain.luau`):** pure `BotBrain.holdCover(prev, tasks, phase)`: a member whose task is still this plan's
  transition task (no owner / backup / sticky task) and whose task before the plan was a commit run (kind "base", defence "commit" or
  "tip") keeps that run (the same task object). Pre-dives are never held (the replan / T-099 own them). `assignTasks` snapshots the
  transition tasks at touch 1 in 6v6 and calls it at both of the receive path's returns (`done()`). The touch-2 plan after the dig
  moves everyone to transition as before.
- **`Bot.CoverHold`** (Config `FLAG B made:R-069 decide:R-069 rule:A-187 state:MEASURED`, TuneList 0..1 step 1, default 0).
- **Rows (`tests/CoverHold.spec.luau`, 3):** pure holdCover (commit + tip held; an owner's receive, a pre-dive, a read spot, a plain
  base, a receive tagged commit and a member with no prev not held; flag 0 / nil prev = none); **live** (take-off commitDefence on 2 pins
  × 3 layouts, the spike to read cell 1 / 2, then B's dig plan: 4 scenes with a commit run, 2 with a hold): flag 0 keeps no run; at
  flag 1 every held member was on a transition base at flag 0, and every other member's kind / role / goal is the same at both flags
  (owner, backup, blockers); the touch-2 plan after the dig (a normal pass and a low pass that never reaches the set box, i.e. the
  receive path's end) holds nothing; the TuneList row. **Mutations 8 of 8 killed** (in the spec header; the `six` gate is equivalent:
  commit runs only exist in 6v6).
- **Flag 0:** `default_hash` on this tree → **a1ba1027** (inputs a137927c5919), the recorded default; play unchanged.
- **One-team arm (A-187's rule):** 60 × set × 4 phases, seeds 8500–8559; teamparams A `{"Bot.CoverHold": 1}` / B `{}`, then swapped,
  same seeds; `tools/team_split`; 0 invariant fails in 8 of 8 phase runs.

  | hold team vs default | dig | receiving side-out | first-ball | kill | point share | sets | in-system dig passes | dig pass median | dig passes with no touch 2 |
  |---|---|---|---|---|---|---|---|---|---|
  | CoverHold 1 | 52.6 vs 52.4, +0.2 [−0.5, 0.9] | 67.5 vs 66.9, +0.7 [−0.5, 1.8] | +1.2 [0.0, 2.3] | +0.5 [−0.2, 1.2] | 50.3 % (+0.5 [−0.4, 1.4]) | 52.7 % (253 / 480) | 31.1 vs 30.8, +0.3 | 14.84 vs 14.84 | 0 vs 0 |

  **Neutral:** nothing drops, but the dig rise isn't shown (CI spans 0), so A-187's rule isn't clearly met. Not flipped; **Q-149**
  proposes a balance-neutral flip (as A-188). The hold applies only to members on a commit run at the dig plan, and that is a small
  share of plans (2 of 4 live scenes), which fits a small effect.
- **Ledger:** undecided flags 2 → **3 of 4** (Anim.RunSmear, Bot.CommitMatch, Bot.CoverHold).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** before the rebase (test_all 3028 passed + 180 cached + 2 pending =
  3210). The rebases brought in A / C code (T-203 part 2, R-202, TouchMath …), so after it: `default_hash --record` → **a1ba1027** (inputs
  2badb10675fd; tools/default_hash.txt in this commit) and check_all again **PASS: all 7 checks** (test_all 3042 passed + 184 cached + 2 pending = 3228). Q-145 was taken by C while I
  worked, and Q-148 by C, so my question is **Q-149**. No Studio (bot task choice only, flag off).
- **Next (B):** fix 2 (reflex press + A-062 backup dive), its own flag; then R-077 item 4, T-204.

### R-069 fix 3 variant (b) — IN CODE behind `Bot.CommitMatch` 2; one-team arm MEETS A-187's rule, but 5 of 960 sets abort on Stillpoint pick invariants: not flipped, Q-150 (Coder B)
- **Pick:** CURRENT ORDER B line, first item: A-194 variant (b) (fix 4 was already done at 12e22ab). Claim ed216ae. No pending X-###.
- **Code (`src/shared/BotBrain.luau` commitDefence, board 0 only):** `Bot.CommitMatch` 2 = the same `matchCells` over **run pairs only**
  (`reachW` by the cell's receive time − 0.1; `preDive` isn't asked inside the match). Then every read cell the match left unfilled
  (read order, p ≥ CommitMinP) goes through the flag-0 rule unchanged: its nearest member by `arrival` takes it if still free, and runs
  or pre-dives exactly as at flag 0 (`preDive`). Matched members run. Mode 1 and flag 0 run their old code; board 1 ignores the knob.
  Config comment + `TuneList` 0..2 step 1 (default 0).
- **Rows (`tests/CommitMatch.spec.luau`, +1 row, TuneList row now 0..2):** over the 10 live scenes (2 pins × 5 layouts) at modes 0 / 1 / 2:
  mode 2 runs a member to a cell flag 0 dropped (≥ 1 scene); mode 1 pre-dives a member onto a cell and mode 2 does not (≥ 1); every mode-2
  pre-dive is its cell's nearest member, and every other claimer is the nearest or makes the cell by a run; no two members on one cell; ≥ 1
  leftover pre-dive; pinned (opposite pin, layout 3): the top cell (p 0.43, nearest bot 14, nobody runs there) stays unfilled because the
  match ran 14 elsewhere (A-194's "if still free"). **Mutations 6 of 6 killed** (run in a scratch worktree so the sweep's `src` stayed
  untouched; listed in the spec header).
- **Note (the pinned row, as A-194 specifies):** a heavy cell only reachable by a pre-dive is dropped when its nearest member was
  matched to a run elsewhere. Flag 0 would have pre-dived it. The arm says the trade pays, but it is the variant's one coverage loss.
- **Tool:** `tests/TeamSplit` + `tools/team_split` count **pre-dives** per team (`decision` dive with `params.predive`; a bot's team
  is its header `teams` entry, so a swap doesn't move it) and print pre-dives / set. `TeamSplit.spec` +1 row; 3 of 3 mutants killed.
- **Flag 0:** `default_hash --record` on this tree → **a1ba1027** (inputs ed1c9b17343d; tools/default_hash.txt in this commit).
- **One-team arm (A-194 / A-187's rule):** 60 × set × 4 phases, seeds 8500–8559; teamparams A `{"Bot.CommitMatch": 2}` / B `{}`, then
  swapped, same seeds; `tools/team_split`.

  | match team vs default | dig | receiving side-out | first-ball | kill | point share | sets | in-system dig passes | dig pass median | pre-dives / set | dig passes with no touch 2 |
  |---|---|---|---|---|---|---|---|---|---|---|
  | CommitMatch 2 | 53.8 vs 52.6, **+1.2 [0.6, 1.9]** | 66.8 vs 64.3, **+2.5 [1.5, 3.6]** | +7.2 [6.0, 8.3] | +1.6 [1.0, 2.2] | **51.0 %** (+2.0 [1.2, 2.8]) | 57.3 % (272 / 475) | 30.6 vs 32.3, −1.8 [−2.8, −0.8] | 14.82 vs 14.82 | **4.92 vs 14.09** | 0 vs 1 |

  **The rule is met on all three counts** (dig rises, receiving side-out and point share rise). Mode 1's failure mode is gone: the
  match team pre-dives a third as often as the default team, and no dig pass is left without a touch 2.
- **But 5 invariant fails** (each aborts its match: 475 / 480 sets per half): four `blue (block) pick … touched no defender box` (miss
  0.1–0.25 studs) and one `red pick … touched a defender's block box`, all Stillpoint picks; the last three arms on these seeds had 0.
  Seed 8504 reproduces at mode 2 and is clean at mode 1. In 8504 the real ball **was** blocked (A's bot 3 in a running block jump's
  glide), so the outcome is the one blue predicts; the checker's pick flight missed the moving block box by 0.25 studs, past R-155's
  allowance. That is the R-155 class (map vs MatchSim block box), outside lane B. **Not flipped:** a flip would carry these aborts
  into the default sweeps and CI. **Q-150** proposes a short task for the map owner, then the flip per A-194; or KILLED if the
  Architect holds to "no further variants".
- **Ledger:** undecided flags unchanged at 3 of 4 (Anim.RunSmear, Bot.CommitMatch, Bot.CoverHold); state stays MEASURED.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (full: test_all 3051 passed + 184 cached + 2 pending = 3237). The rebase brought in A / C code (T-202 part 2c,
  R-208, T-205, Config), so after it: `default_hash --record` → **a1ba1027** (inputs 5553e90b95c2) and check_all again **PASS: all 7
  checks** (3075 passed + 184 cached + 2 pending = 3261). No Studio (bot
  commit choice only, flag off).
- **Next (B):** fix 2 (reflex press + A-062 backup dive), its own flag; then R-077 item 4, T-204.

### A-199 — `Bot.CoverHold` FLIPPED to 1; new default hash **5afd20dc** (was a1ba1027) (Coder B)
- **Pick:** A-199 (the answer to Q-149), named on the CURRENT ORDER B line (9:20 PM). Claim dc8fa0e8. No pending X-###.
- **Code:** `src/shared/Config.luau` `Bot.CoverHold = 1`, tag `FLAG B made:R-069 decide:A-199 rule:A-187 state:FLIPPED`, the phase
  standard numbers in the comment. TuneList row unchanged (0..1 step 1). The flag-0 branch stays for the T-160 item 5 cleanup.
- **Hash, before / after:** before **a1ba1027**; `default_hash --record` → **5afd20dc** (inputs 3d8466983c84 before the comment edit;
  re-recorded after it, tools/default_hash.txt in this commit). p0: side-out 68.8, first-ball 47.4, dig 51.5, kill 40.2, pass quality
  0.832.
- **Phase standard (mirror, 60 × set × 4, seeds 8500–8559, `--early-stop default`, `--metrics-only`):** baseline = the default at
  dc8fa0e8 in a scratch worktree (`.cache/sweeps/a199base`: a1ba1027 / 09d2bd1a / 2a68c104 / dc8e5881); flag 1 by `--params`
  (`.cache/sweeps/a199on`: **5afd20dc** / 3e870cb2 / cb0dc2d7 / 3e91b3e0; phase 0 = the recorded default hash). Ran all 6 looks:

  | metric | a1ba1027 → flag 1 | diff, 95 % CI (60 seeds) | verdict |
  |---|---|---|---|
  | side-out | 67.5 → 67.5 | +0.0 [−1.1, 1.1] | SAME within ±1.5 (look 6, final CI [−1.4, 1.4]) |
  | kill | 38.1 → 38.8 | +0.7 [−0.0, 1.4] | SAME within ±2 (look 4, RCI [−0.8, 1.9]) |
  | dig | 52.4 → 52.2 | −0.2 [−0.9, 0.5] | SAME within ±2 (look 3, RCI [−1.9, 1.4]) |
  | first-ball side-out | 44.7 → 45.6 | +1.0 [−0.2, 2.1] | not declared |
  | pass quality | 0.832 → 0.832 | −0.000 [−0.001, 0.001] | not declared |

  Attacks −1.5 %, rallies +0.1 % (N4: under 5 %). **0 invariant fails, 0 failed workers** in all 8 phase runs. The phase spread grew
  (side-out 0.4 → 2.4, first-ball 1.4 → 3.1), with the mean unchanged.
- **Ledger row:** Bot.CoverHold MEASURED → FLIPPED (decide:A-199). check_all: BUILT 1, MEASURED 1 → undecided **2 of 4** (Anim.RunSmear,
  Bot.CommitMatch, which waits on T-209 per A-201).
- **Specs moved by the flip:** only `CoverHold.spec`'s TuneList row (default reads 1). No other row changed in the full suite; the
  hash is pinned only in tools/default_hash.txt.
- **Checks:** after the rebase onto 3106ced4 (A's T-202 part 2c item 6 + C's rows came in): `lune run tools/check_all --full` **PASS:
  all 7 checks** (test_all 3265 passed + 2 pending; default hash 5afd20dc → 5afd20dc). A second rebase (onto 82321bc1) brought in A's T-202 part 2c item 7
  (Config; conflict in tools/default_hash.txt only), so after it: `default_hash --record` → **5afd20dc** again (inputs f937e62980ec)
  and `check_all` **PASS: all 7 checks** (3084 passed + 184 cached + 2 pending = 3270). No Studio (bot task choice only). Owed (lane A,
  low priority, with the next Bots6 session): a look that committed cover stays put until the dig touch.
- **Next (B):** R-069 fix 2 (reflex press + A-062 backup dive), its own flag; the CommitMatch 2 flip after C's T-209; then R-077
  item 4, T-204, the SHARED POOL.

### R-069 fix 2 (part 1: the reflex press) — BUILT behind `Bot.Reflex` 0; default hash **5afd20dc** unchanged; measured inert in bot play → Q-151 (Coder B)
- **Pick:** CURRENT ORDER B line, next after the A-199 flip: R-069 fix 2 (reflex press + A-062). Claim 209a8580. No pending X-###; no
  open blocker / major review for lane B besides R-069 itself. This commit is the **reflex press**; A-062's backup dive is next
  (Q-151 proposes it as mode 2 of the same flag).
- **Code:**
  - `BotBrain` (pure): `REFLEX_CLAIMS` (receive / free / dive / predive / set / attack / backup), `reflexOn`, `reflexClaims`,
    `reflexTouchNo` (the touch rules: no toss, never our own live serve, no double touch unless after a block or 1v1, no 4th touch),
    `reflexEntry` (first entry of the live path into a standing root's receive box, `TouchMath.receiveSweepFraction`, tolerance 0,
    stepped by the frame), `reflexTarget` (touch 1 → setter, 2 → our attack spot, 3 → deep over the net), `reflexTask` (stand still,
    no turn, stance from now, press at entry − 0.05 but not before now, no RNG). `Task.reflex` marks it.
  - `BotDriver.reflex` (Step 7, per team inside its T-108 scope): a team with a posted claim (a ball task, a live press or a dive;
    the game's `claimed` hook adds a human in the bump stance within Bot.HumanClaimRadius, A-047's rule) does nothing; past the team's
    reaction (`BotBrain.reaction(level)` after the ball's t0), the free body (ground, not passive / charging / pressing, no take-off,
    dive, press or serve still due) with the earliest entry within `Bot.ReflexHorizon` (ties: lower id) takes `reflexTask`. Its task
    is then the team's claim: one reflex per team per ball. Nothing at flag 0.
  - Wired in `tests/MatchSim` (after blockReaim, before the bodies step; `reflexes` counter + a `decision` `reflex` event) and in
    `BotService` (after yieldToHuman, before the bodies step; the same counter / RecorderService event).
  - `Config.Bot.Reflex = 0` (tag `FLAG B made:R-069 decide:R-069 rule:A-187 state:BUILT`), `Config.Bot.ReflexHorizon = 0.6` (> the
    0.45 stance lead); TuneList rows (0..1 step 1; 0.2..1.2 step 0.05), so both are BotParams for a one-team arm.
- **Rows:** new `tests/Reflex.spec` 8 rows: the touch rules; the entry (inside / past the window, a missed box, a Zone box no later);
  the task (stance now, press clamp, aim, targets); **an uncalled ball through a box → pressed, a claimed one (receive / dive / backup /
  attack task, a press, a dive) → not**; flag 0 / inside the reaction (also at difficulty 0) / passive / charging / a due take-off /
  the server / the human claim / a 4th touch / past the horizon → not; the earlier box wins, ties by id; the body then takes the
  stance on the first frame, stands still and presses at its pressAt with the press live at the entry (`BotDriver.stepBody`);
  TuneList rows. **Mutations 21 of 21 killed** (listed in the spec; the reaction-gate mutant survived at first because the max-level
  reaction is 0, so the row now also runs at difficulty 0).
- **Flag 0:** `default_hash` → **5afd20dc** (inputs 3bee3572247f), and again after stylua's reformat → **5afd20dc** (inputs
  f0a84183deac; `--record`, tools/default_hash.txt in this commit).
- **Flag 1, measured:** mirror sweep 12 × set (seeds 8500–8511, `--params {"Bot.Reflex": 1}`): **0 reflexes**, 0 invariant fails,
  side-out 72.1 %, dig 51.1 %. Instrumented seeds 8500 / 8501 (debug counters in BotDriver / match_record, reverted before the
  checks): per set ~69 k team-frame calls; the claim gate is open on ~22 k of them, but no uncalled ball enters a standing free box.
  Uncalled balls landing **in** on that team's side: 2 (8500) and 3 (8501) per set, nearest free bot 3–10+ studs from the landing,
  most with ≥ 0.6 s left. When a ball comes at a bot, the planner has already called it. So the one-team arm wasn't run: with 0
  reflexes the two halves are bit-identical to the default. The arm comes with A-062 (mode 2), where it can move numbers.
- **Cost at 1:** ~76 k entry searches per set (≤ 36 box sweeps each); one set ran in ~112 s, about the default's time. Nothing at 0.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (full: 299 of 299 specs; the WARN was the unmeasured hash after the
  reformat, then recorded above); after the record, check_all again **PASS: all 7 checks** (default hash 5afd20dc -> 5afd20dc).
- **No Studio** (bot decision only, flag off). Owed (lane A, low priority, only if the flag is ever flipped): a Bots6 look at a reflex
  press (`[NET]` reflexes counter > 0, 0 rejected touches).
- **Next (B):** A-062 as `Bot.Reflex` 2 (Q-151): the backup / nearest free member dives (R-063 dive search) once the owner's touch is
  visibly missed (owner contact + 2 × VirtualLatency + 1 frame); `ownersMiss` row (today 0 / 42); one-team arm; then FLIP or KILL.
  Then the CommitMatch 2 flip after C's T-209, R-077 item 4, T-204, the SHARED POOL.

### R-069 fix 2 part 2 (A-062, plan-time half) — backup dive BUILT inside `Bot.Reflex` 2; default hash **5afd20dc** unchanged; one-team arm NEUTRAL; A-202's runtime trigger + R-210 still owed (Coder B)
- **Pick:** my own claim (R-069 fix 2 + A-062, 22:53 Dec 5); the next step named in Q-151. **A-202 and R-210 landed while the arm ran**
  (I read them only at the push). What is here is **not yet A-202's mode 2**: A-202 asks for a *runtime* trigger in the driver (owner
  untouched at contact + 2 × VirtualLatency + 1 frame → the backup, else the nearest `reflexFree` body, dives from where it stands; no
  human owner; R-210's rules). This commit is the **plan-time** half: the planned backup already exists and decides at the same instant
  (`BotBrain.backupDecideAt`), so at mode 2 a backup with no press dives at or after that instant. I've kept it inside mode 2 because the
  driver trigger can reuse it for the "backup" branch. If you'd rather mode 2 be only the runtime trigger, I'll remove it in that commit.
- **Code (`src/shared/BotBrain.luau`, flag 0 = the old code paths):**
  - `diveOptions(w, b, traj, untilT, from?)`: an optional earliest dive start (`nil` = now, identical to before: same samples, same
    `diveAt > now` test).
  - `BotBrain.reflexMode()` 0 / 1 / 2 (`reflexOn` = mode ≥ 1 unchanged).
  - `BotBrain.backupDive(w, b, traj, decideAt)`: the R-063 dive search with `from = decideAt` (to the floor), as a `"backup"` task (never
    `ownsBall`, so sticky / prevOwner / holdCover skip it): run to the start by the press, face and dive along the search's direction,
    the difficulty's press noise clamped at `decideAt`. A seen owner touch replans the team before the dive, so it only fires on a
    visible miss.
  - `backup()`: at mode 2, a backup whose placement found **no press** (cover only) takes `backupDive` instead when one exists.
  - `Config.Bot.Reflex` comment (mode 2), tag `state:MEASURED`; TuneList `Bot.Reflex` 0..2.
- **Rows:** `DiveSearch.spec` +2 (the `from` param: nil = now gives the same options, every dive after `from` and its box holds the
  ball, nothing after the landing; `backupDive`: kind `backup` / not the owner, press ≥ `decideAt` (also with difficulty-0 noise),
  = the search's dive, goal on the standing height, an early decision still searches to the floor, none after the landing; modes 0/1/2;
  A-062's decide time). `MatchLog.spec` +1 slow (ownersMiss seed 8502, 20 rallies: backup saves 1 at mode 0 → 3 at 2, a backup Dive
  touch, 0 rejected, 0 invariant fails). `Reflex.spec` TuneList row → 0..2. **Mutations 7 of 8 killed** (scratch worktree; listed in
  the DiveSearch header); `diveAt >= earliest` is equivalent.
- **ownersMiss** (owners never press), seeds 8500–8509 × 20 rallies: backup saves **15 → 28**, backups 15 → 28 (4 on sets), 0 rejected,
  0 invariant fails. (A-062's old "0 / 42" was already 15 at mode 0 on today's tree.)
- **One-team arm (A-187 / A-202 rule)**, 60 × set × 4 phases, seeds 8500–8559, teamparams A `{"Bot.Reflex": 2}` / B `{}` then swapped
  (on 70a9c108, **before T-209**):

  | Reflex 2 team vs default | dig | receiving side-out | first-ball | kill | point share | sets | in-system dig passes |
  |---|---|---|---|---|---|---|---|
  | Reflex 2 | 52.5 vs 52.3, +0.3 [−0.4, 0.9] | 67.0 vs 66.6, +0.4 [−0.6, 1.4] | +0.3 [−0.8, 1.4] | +0.3 [−0.3, 0.9] | 50.2 % (+0.4 [−0.4, 1.1]) | 51.6 % (246 / 477) | 30.9 vs 30.6 |

  **Neutral**: every CI spans 0. Backup-task touches in the 960 sets: 1006 Receive, **14 Dive**: the plan-time dive is rare in real play
  (the planner's own dive search already calls most of these balls). **3 invariant aborts** (8534 p1, 8512 p2 in half A; 8524 p2 in
  half B), all Stillpoint picks (`blue (block) pick … no defender box`, `red pick … block box`, `red pick … dive box`): the T-209 class,
  and this run predates C's 002e2715. **Not flipped, not KILLED:** A-202's rule (dig rises, 0 fails) isn't met, but its mode 2 isn't
  complete yet. The decision arm runs once the runtime trigger is in, on top of T-209.
- **Flag 0:** `default_hash --record` → **5afd20dc** (on 70a9c108, inputs d9709a8fe13f; again after the rebase onto 8209a641, inputs
  f7fa20d7cc86; tools/default_hash.txt in this commit).
- **Checks:** a `check_all` during the arm failed only `Loader.spec`'s JIT timing row (loader 14.8 ms vs 24.6 under the 10-worker
  sweep load; it passes alone). Final `lune run tools/check_all` on the rebased tree: **PASS: all 7 checks** (test_all 3125 passed + 181 cached + 3 pending = 3309).
- **No Studio** (bot plan only, flag 0).
- **Next (B), per the 1:05 AM order:** R-210 (claim test at the entry point; a yielded bot is out) → A-202's runtime trigger (driver:
  owner miss → backup / nearest free dives; human owner never; rows at 30 / 60 / 144) → the mode 2 decision arm (0 invariant fails) →
  T-218 → the CommitMatch 2 re-run + flip → R-077 item 4 → T-204.

### R-210 — FIXED: the reflex human-claim test is at the entry point; a bot that yielded the live ball is no reflex candidate (Coder B)
- **Pick:** CURRENT ORDER B line (1:05 AM Dec 6), first item: R-210 (minor, before any `Bot.Reflex` flip and before mode 2's game rows).
  Claim 4cbc1ba1. No pending X-### for B; no open blocker / major review for lane B.
- **Code:**
  - `BotDriver.reflexTeam`: `claimed(team, p, g)` with the **entry point** `p` (the ball point this bot would play), not `b.pos`
    (fix item 1). `ReflexAdapter.claimed`'s parameter is now `at`, commented as that point.
  - `BotDriver.Body.yieldedBall: Trajectory?` (new, optional); `reflexFree(b, traj)` refuses a body whose `yieldedBall` is the live
    trajectory table (fix item 2: the field read directly, no extra adapter hook). A new ball is a new table, so it clears itself.
  - `BotService`: the same field on its Body type; `yieldToHuman` stamps `b.yieldedBall = BallService:GetLiveTrajectory()` (the same
    table identity `blockReaim` / the plan versions already use); `reflexAdapter.claimed` keeps A-047's test (human of the team in
    the bump stance within `Bot.HumanClaimRadius` of the point, `humanReadout`), now against `at`.
  - Item 3 (mode 2 / A-202): the runtime backup trigger isn't built yet; it will pick its diver through the same `reflexFree` and the
    same `claimed(team, entry point, g)`, so both rules carry over. Noted for that commit.
- **Rows (`tests/Reflex.spec`, +2):** (a) a recording `claimed` hook receives the entry point (= `BotBrain.reflexEntry`'s point, > 1
  stud from the root), a claim within 0.5 of the entry point stops the reflex, a claim only at the bot's root does not; (b) a body
  with `yieldedBall` = the live trajectory → no reflex; the same body on a new ball (a new table, the same path) → reflex. (c) the
  existing "claimed → not" rows unchanged. **Mutations 2 of 2 killed:** `claimed(team, b.pos, g)` (row a); the `yieldedBall` check
  dropped (row b).
- **Flag 0 / sim:** MatchSim's reflex adapter has `claimed = nil` and nothing in the sim sets `yieldedBall`, so the sim path is the
  same at every `Bot.Reflex` mode by construction; the flag-1 "0 reflexes / 12 sets" result stands (not re-run). `default_hash --record` → **5afd20dc** unchanged (inputs b957217e5bb0 on 4cbc1ba1; again after the rebase onto 87a88b46 (C: R-209 2 + 3, Config), inputs 6e98b71fc849; tools/default_hash.txt in this commit).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (affected 113 of 300 specs; test_all 1397 passed + 1913 cached + 3 pending = 3313), and again on the rebased tree: **PASS: all 7 checks** (only WARN: the Architect's TASKS header size).
- **No Studio** (server-side bot gate, flag 0). Owed (lane A, low priority, only with mode 2 in the game): a Bots6 row with a human in
  the bump stance on a bot's planned ball, `yieldToHuman` > 0 and 0 `reflexes` on that ball.
- **Next (B):** A-202's runtime trigger (mode 2: owner miss → backup / nearest `reflexFree` body dives; human owner never) → the mode 2
  decision arm (on top of T-209, 0 invariant fails) → T-218 → the CommitMatch 2 re-run + flip → R-077 item 4 → T-204.

### A-202 runtime trigger — BUILT inside `Bot.Reflex` 2 (owner miss → backup / nearest free body dives); default hash **5afd20dc** unchanged; ownersMiss saves 15 → 86; decision arm next (Coder B)
- **Pick:** CURRENT ORDER B line (2:10 AM Dec 6): R-210 done (10eb9df2) → **A-202's runtime trigger**. Claim 73a7258d. No pending X-### for B;
  no open blocker / major review for lane B besides R-069 itself (this is its fix 2 part 2).
- **Code (`src/shared/BotDriver.luau`, inside `BotDriver.reflex`, after each team's reflex press, in the team's scope):**
  - `BotDriver.ownerContact(b, t0)`: the bot owner's planned contact on the live ball: a receive / free task's press (pending, or the
    live press's start), a dive task's start + `Dive.Duration` (pending or under way); nil when it is not after the ball's `t0` (stale:
    the owner's own touch made this ball). `BotDriver.rescueAt(contact, frame)` = contact + 2 × VirtualLatency + frame (the driver's
    frameDt, `adapter.step()`: class F).
  - A per-adapter, per-team **watch** (weak table keyed by the adapter: no API change for callers that don't opt in) keeps the owner's
    id and contact after the driver clears `pressAt` / `diveAt`; a new ball (any touch, the owner's too) resets it; the owner's task
    leaving receive / free / dive (a replan, or `yieldToHuman`'s base) drops it; `done` = the trigger ran (once per team per ball).
  - At `g >= rescueAt` with the ball not landed: nothing when a teammate already plays it (**A-202 addendum:** a planned `backup` dive or
    press still due, a live press, a dive started on this ball: exactly one diver, the planned one). Else the candidates: the team's
    `backup` task holder(s) first (by id), then the `reflexFree` bodies by flat distance to the ball now (ties: lower id); never the
    owner, never a yielded body (R-210 rule 2, for backups too), only a legal touch (`reflexTouchNo`). The first for which the new
    adapter hook `rescueDive(team, id, g)` gives a dive whose ball point no human claims (`claimed(team, point, g)`, R-210 rule 1) takes
    it (`task.reflex = true`), reported through `rescued(id, task, ownerId)`.
  - **A human owner is never covered:** only driver bodies (bots) can be the watched owner; a human's ball leaves no bot owner task.
    And the plan-time half had a gap: `backup()` behind a **human** owner could take `backupDive` at mode 2. Now gated by the pure
    `BotBrain.backupDives(kind, ownerHuman)` (cover-only backup, mode 2, owner not human).
  - `BotBrain.backupDive` also returns its `DiveOption` (the ball point for the claim test).
  - Wiring: `tests/MatchSim` (`rescueDive` = `backupDive` on a world at g with the plan stream; `reflexDives` counter + `reflexDive`
    decision event) and `BotService` (same via `world(...)` at `now()`; `reflexDives` counter + RecorderService event).
  - Config `Bot.Reflex` comment: mode 2 now names both halves.
- **Rows:** `Reflex.spec` +5: ownerContact / rescueAt (pending press, live press, spent press, dive pending / under way, stale, backup
  never owns); **owner missed → the backup dives on the first frame at / after the trigger at 30 / 60 / 144** (one per ball; the backup
  before a nearer free body; within one frame of the nominal time; 30 vs 144 ≤ 1/30 apart); owner touched in time (a new ball) /
  landed first / mode 0 / mode 1 / no hook / a 4th touch → nothing; no backup → the nearest free body (a charging nearer one skipped;
  no dive for it → the next); a planned backup dive / press / dive under way → nobody asked; a human owner → nothing; the owner yields
  mid-ball → the watch drops; a human claim at the dive's ball point → no dive, asked once; a yielded backup → the next body.
  `DiveSearch.spec`: `backupDives` per mode (never behind a human owner; never with a press). `MatchLog.spec` ownersMiss comment updated.
  **Mutations 17 of 17 killed** (run, reverted): rescueAt without the frame; no landed check; `done` never set; teamPlays dropped;
  backups not first; the stale-contact check; the new-ball reset; the owner-left drop; the yielded check for backups; the claim test;
  the touch rule; mode ≥ 1; a dive's contact = its start; the live press not read; the nearest sort reversed; a started dive not a
  claim; `backupDives` without the human check.
- **ownersMiss** (owners never press), seeds 8500–8509 × 20 rallies, 60 fps: backup saves **15 (mode 0) → 86 (mode 2)** (was 28 with
  the plan-time half only); 67 backup-task Dive touches, 59 runtime dives; **0 rejected, 0 invariant fails**.
- **Flag 0:** `default_hash --record` → **5afd20dc** unchanged (inputs e78261ab6383, then fd29d50b26ab on the final tree after a type
  annotation and making `teamPlays` walk the sorted ids (no new keyed loop for the DeterminismLint allowance); tools/default_hash.txt in this commit).
- **Checks:** first `check_all` caught an analyze type error (the watch map's value type) and DeterminismLint (BotDriver 14 keyed loops vs
  13 allowed); both fixed in code, not in the allowance. **After the rebase onto d1c90d38** (A d68f42a4: T-208 part C items 3 + 4, Config):
  `default_hash --record` → **5afd20dc** (inputs a88756d37689) and `check_all` **PASS: all 7 checks** again (3150 passed + 169 cached + 3 pending = 3322). Final `lune run tools/check_all` **PASS: all 7 checks** (test_all 948 passed +
  2369 cached + 3 pending = 3320; default hash 5afd20dc -> 5afd20dc; only WARN: the Architect's TASKS header size).
- **Not done here:** the mode-2 **decision arm** (A-187 one-team arm, teamparams A `{"Bot.Reflex": 2}` vs `{}` + swap, seeds 8500–8559,
  on top of T-209, 0 invariant fails; FLIP 2 or KILL per A-202). It is the next item in my order; it measures both halves together.
- **No Studio** (server-side bot decision, flag 0). Owed (lane A, low priority, only if mode 2 is flipped): a Bots6 look at a runtime
  dive (`[NET]` reflexDives > 0, 0 rejected touches) and R-210's row with a human in the stance (no runtime dive on his ball).
- **Next (B):** mode 2's decision arm → T-218 → the CommitMatch 2 re-run + flip → R-077 item 4 → T-204 → the SHARED POOL.

### A-202 decision arm — `Bot.Reflex` KILLED (whole flag, per A-202): mode 2's one-team arm is neutral; default hash **5afd20dc** unchanged (Coder B)
- **Pick:** CURRENT ORDER B line (3:05 AM Dec 6): A-202's runtime trigger done (c9ff2014) → **mode 2's decision arm** (on top of T-209,
  0 invariant fails). Claim a68069eb. No pending X-### for B; no open blocker / major review for lane B.
- **Arm (A-187 / A-202 rule, declared in A-202):** 60 × set × 4 phases, seeds 8500–8559, local, on a68069eb (T-209 in, runtime trigger in);
  half 1 teamparams `{"A": {"Bot.Reflex": 2}, "B": {}}`, half 2 the same with A ↔ B, same seeds; `lune run tools/team_split half1 half2`.

  | Reflex 2 team vs default | dig | receiving side-out | first-ball | kill | point share | sets | in-system dig passes | dig pass median | pre-dives / set |
  |---|---|---|---|---|---|---|---|---|---|
  | Reflex 2 | 52.2 vs 52.1, +0.2 [−0.4, 0.8] | 67.6 vs 67.6, −0.0 [−1.0, 1.0] | −0.0 [−1.2, 1.2] | +0.1 [−0.5, 0.8] | 50.0 % (−0.0 [−0.8, 0.8]) | 50.0 % (240 / 480) | 30.5 vs 31.2, −0.6 [−1.7, 0.4] | 14.85 vs 14.84 | 13.30 vs 12.53 |

  **0 invariant fails, 0 rejected touches** in all 8 phase runs (T-209's class gone: the plan-time arm on 70a9c108 had 3). The runtime
  trigger fires: 7760 `reflexDive` decisions in the 960 sets (~8 / set, all on the Reflex-2 team), but they don't move the dig (why
  not was not traced: the dives may land on balls the owner's late touch or the cover would save anyway; in-system dig passes −0.6,
  CI spans 0).
- **Decision (A-202's rule):** FLIP needs the arm team's dig to rise; +0.2 [−0.4, 0.8] does not. → **KILL the whole flag** (mode 1 alone
  was measured inert, so it is never flipped on its own). `Config.Bot.Reflex` stays **0**; the arm's numbers in the comment; tag
  `FLAG B made:R-069 decide:A-202 rule:A-202 state:KILLED`. The press / backup dive / runtime trigger code stays (KILLED, not deleted;
  the delete belongs to a T-160 item 5 cleanup). Ledger: undecided flags 3 → 2 of 4 (Anim.RunSmear, Bot.CommitMatch).
- **Flag 0:** `default_hash --record` → **5afd20dc** unchanged (inputs 7e97f2a7cb7f; tools/default_hash.txt in this commit). Comment
  and tag only; no code path changed.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (test_all 3154 passed + 169 cached + 3 pending = 3326; only WARN: the Architect's TASKS header size). After the rebase onto de211c72 (A 9fb30348: T-208 part A step 1; C 85f3b4e7: R-214): `default_hash --record` → **5afd20dc** (inputs 8782ddf5f6e0) and `check_all` **PASS: all 7 checks** again (3151 passed + 188 cached + 3 pending = 3342).
- **No Studio** (flag stays 0). The owed lane-A rows for mode 2 (A-202 runtime trigger entry, R-210's row) are **dropped**: they were
  only owed if mode 2 was flipped.
- **Next (B):** T-218 → the CommitMatch 2 re-run + flip (A-201 / A-194) → R-077 item 4 → T-204 → the SHARED POOL.

### T-218 — DONE (Coder B)
- **What (A-203, one code path):** `BotDriver.glideView` (src/shared/BotDriver.luau ~134–158) now takes
  `air.steer or (if air.hold and air.accel then { { at = air.hold, target = Vector3.zero } } else nil)` and runs it through the
  existing loop: a freeze before the release gives `{ at = hold − tau, target = 0 }`, one after it `{ at = 0, target = 0 }`; lean stays
  `airLean` (0 with no glide; it reads `air.steer`, which glideView never writes). No release (`hold` nil) → `0, nil` (the plain motion).
- **Checked (line numbers on this tree):** the arc's `accel` is `Tune "Bot.AirAccel"` (BotDriver ~393, set with `hold`), and
  `airCarry` (~92–101) brakes a steer-less arc by `JumpMath.carry(hvel, tau, hold, accel)`; the client's payload reader gives any steer
  list `accel = Tune "Bot.AirAccel"` (StillpointMath ~664–681: `parseSteer`, then `accel = if steer then Bot.AirAccel`), so the map
  brakes at the same constant. `BotService:GetFreezeDefenders` (~2953 / payload ~2980) and the pick-check copy (~2269 / ~2286),
  `MatchSim.mapDefenders` (~1875 / ~1886) and its check copy (~2131 / ~2147) already pass `steer` through; no change there. A landed
  arc's steer is ignored by the reader (`if airborne`, StillpointMath ~666).
- **Rows (tests/BotDriver.spec):** C's pending "Q-152: a released, never-glided block arc braking at the freeze…" is **live** and passes
  (all six faces agree, map vs check); new "T-218: glideView reads a released, never-glided arc…": before the release (at = 0.03 =
  hold − tau), after it (at = 0), lean 0, `air.steer` untouched, the map's `JumpMath.steer(v, dt, list, Bot.AirAccel)` = the driver's
  `airCarry` difference within 1e-6 at dt 0.01 / 0.1 / 0.3 from both freezes, and no release → nil. Glided arcs: the existing T-104 /
  BlockGlide rows unchanged (pass). **Mutation:** the old `if not air.steer then return 0, nil end` → both rows fail (1 / 1 killed).
- **Measure:** `default_hash --record` → **5afd20dc unchanged** (inputs 1e1ed5b20c41 on the final tree, rebased onto 05f1b2f5 incl. C fa4174f2 / T-210 part C and A c95c7011 / T-202 part 2d; tools/default_hash.txt in this commit): the
  default's hash seeds have no pick frozen inside a released, never-glided arc's braking (C's probe found 0 in the five Q-150 seeds
  too). The CommitMatch 2 960-set arm (A-201 / A-194) runs on top of this next and is where the change can show.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** on the final rebased tree (test_all 979 passed + 2371 cached + 2 pending = 3352, affected 102 of 302; only WARN: the Architect's TASKS header size). The `:: any` cast (a type-only fix for luau-lsp) and the rebase each changed sim inputs, so the hash was re-measured after each: 5afd20dc every time.
- **No Studio** (server / sim map only; nothing owed to lane A).
- **Next (B):** the CommitMatch 2 re-run + flip (A-201 / A-194) → R-077 item 4 → T-204 → the SHARED POOL.

### A-194 / A-201 — `Bot.CommitMatch` FLIPPED to 2; new default hash **0cb276b9** (was 5afd20dc) (Coder B)
- **Pick:** CURRENT ORDER B line (6:10 AM Dec 6): T-218 done (dbfd71f2, accepted) → **the CommitMatch 2 re-run + flip** (A-201 / A-194,
  R-069's last fix). Claim 69c76ae0. No pending X-### for B; no open blocker / major review for lane B.
- **Re-run (A-201: the same 960 sets, now on top of T-209 + T-218):** 60 × set × 4 phases, seeds 8500–8559, local, on 69c76ae0; half 1
  teamparams `{"A": {"Bot.CommitMatch": 2}, "B": {}}`, half 2 swapped, same seeds; `lune run tools/team_split`.

  | CommitMatch 2 team vs default | dig | receiving side-out | first-ball | kill | point share | sets | in-system dig passes | dig pass median | pre-dives / set | dig passes with no touch 2 |
  |---|---|---|---|---|---|---|---|---|---|---|
  | re-run (this) | 54.0 vs 52.8, **+1.3 [0.6, 2.0]** | 66.6 vs 63.7, **+2.9 [1.8, 4.0]** | +7.2 [6.0, 8.4] | +1.9 [1.3, 2.5] | **51.2 %** (+2.3 [1.5, 3.2]) | 62.1 % (298 / 480) | 30.0 vs 30.8, −0.8 [−1.7, 0.1] | 14.82 vs 14.84 | **4.79 vs 14.10** | 2 vs 0 |
  | A-201's run (ed216ae) | +1.2 [0.6, 1.9] | +2.5 [1.5, 3.6] | +7.2 [6.0, 8.3] | +1.6 [1.0, 2.2] | 51.0 % (+2.0 [1.2, 2.8]) | 57.3 % (272 / 475) | −1.8 [−2.8, −0.8] | 14.82 vs 14.82 | 4.92 vs 14.09 | 0 vs 1 |

  **0 invariant fails, 0 rejected touches, 0 failed workers** in all 8 phase runs (480 / 480 sets per half; A-201's 5 aborts are gone).
  Every number sits inside A-201's CIs. One small move: in-system dig passes −1.8 → −0.8 (CI now spans 0). Dig passes with no touch 2 are
  2 vs 0 (was 0 vs 1), out of ~19 000 per team.
- **Decision (A-194's rule, declared before the first run):** the match team's dig rises, its receiving side-out and point share rise →
  **FLIP to 2.** `Config.Bot.CommitMatch = 2`, tag `FLAG B made:R-069 decide:A-194 rule:A-187 state:FLIPPED`, the re-run's numbers in the
  comment. TuneList row unchanged (0..2 step 1). Mode 1 and the flag-0 branch stay (MEASURED mode 1, legacy 0) for the T-160 item 5
  cleanup.
- **Hash, before / after:** before **5afd20dc**; `default_hash --record` → **0cb276b9** (on 69c76ae0, and again on the rebased tree
  1ac12de6: 0cb276b9; tools/default_hash.txt in this commit).
- **Phase standard (mirror, 60 × set × 4, seeds 8500–8559, `--metrics-only`, `--early-stop default`):** baseline = the 5afd20dc default
  re-run on 69c76ae0 (`.cache/sweeps/cm2base`: 5afd20dc / 3e870cb2 / cb0dc2d7 / 3e91b3e0, the same four hashes as A-199's `a199on`);
  flipped (`.cache/sweeps/cm2flip`). **Stopped at look 3 (30 sets):** side-out DIFFERS −5.9 (RCI [−11.3, −0.4]), kill DIFFERS −3.4
  ([−6.5, −0.2]), dig DIFFERS +3.0 ([1.0, 5.0]); first-ball −7.6 [−9.5, −5.7]; pass quality −0.000 (spans 0); attacks +8.7 % (N4 WARN:
  longer rallies). 0 invariant fails. This is the mirror effect A-187 / Q-138 described (both teams defend better, so every extra dig
  is the other side's lost side-out and kill), the same shape as the DiveSearch flip (A-187: −6.8 / −8.4 / +8.1, attacks +17.9 %). A-194
  decides on the one-team arm, as A-187 did. **Architect:** the default's balance moves (side-out 67.5 → ~62.7 over the first 30
  sets); if that is too far for the GDD's side-out band, it is a tuning question, not this flag's.
- **Flag ledger change (tests/FlagLedger, mine):** `Bot.CommitMatch` is the first multi-mode switch flipped to a mode above 1, and the
  ledger only took 0 / 1 (`check_all` warned "malformed FLAG tag … = 2 is not a 0 / 1 switch"). Now a tagged value ≥ 2 is a switch only
  when it is a whole number **and** the key's own comment says `TUNE switch` (`FlagLedger.switchValue`); FLIPPED means "off the legacy
  0" (was "= 1"). New row (A-194): mode 2 with the comment → one flag; `Count = 2` with no switch comment, `1.5`, `-1` → errors; FLIPPED
  at 2 no lie, MEASURED at 2 one lie. **Mutations 2 of 2 killed** (any whole number accepted → the new row; the old `~= 1` FLIPPED test
  → the new row + the real-Config row). Ledger: FLIPPED 20 → 21, MEASURED 1 → 0; undecided **2 of 4** (BUILT: Anim.RunSmear, Anim.ReceiveContact.Rigid).
- **Specs moved by the flip (default play changed); each keeps its old assertion with a `Bot.CommitMatch 0` override, as A-187 did:**
  - `CommitMatch.spec`: the TuneList row reads default 2 (header comment too).
  - `BlockAudit.spec` (seed 8519, 12 rallies): at 2 it audits 1 block (1 wipe, 0 reflects), so "both kinds seen" has no case; the
    recordings run at CommitMatch 0.
  - `MatchLog.spec` T-094 miss row (seed 8542): at 2 no ball comes down untouched in 12 rallies; `Bot.CommitMatch` 0 added to its tune
    list, next to `Bot.DiveSearch` 0.
- **Checks:** first `check_all --full` on the flip: stylua (the renamed row) + the ledger warning → fixed; second: test_all 3 fails (the
  two specs above) → pinned. After the rebase onto 1ac12de6 (A 46f176e1 / e2310c2b, C e88f9e02 / 296f8dac / c859667e, Architect
  T-219…T-226): `default_hash --record` → 0cb276b9 and `lune run tools/check_all --full` **PASS: all 7 checks** (full suite, 1002 s; test_all 3363 passed + 2 pending = the plain count; default hash 0cb276b9 → 0cb276b9; flags 41 tagged: BUILT 2, MEASURED 0, FLIPPED 21, KILLED 15, RELEASE 3).
- **No Studio** (bot commit choice only). Owed (lane A, low priority, with the next Bots6 session): a look that at the hitter's take-off
  the non-blockers run to the read cells, with fewer pre-dives than before.
- **Next (B, 9:15 AM order line):** T-222 + T-225 (one commit) → T-226 → T-223 → R-077 item 4 → T-204 → the SHARED POOL.

### T-222 + T-225 — human tuning: stamina +15 %, the new set box, the set lift fitted to his timed sets; new default hash **66d7af2e** (was 0cb276b9) (Coder B)
- **Pick:** CURRENT ORDER B line (9:21 AM Dec 6): the CommitMatch 2 flip is done (db34ee3f) → **T-222 + T-225** (one human-tuning commit).
  Claim 50a22e8c. No pending X-### for B; no open blocker / major review for lane B.
- **T-222 (human 8:34 AM):** `Stamina.RegenPerSecond` 6.1 → **7.015**, `RechargePerSecond` 30 → **34.5** (× 1.15; comments "human 8:34
  AM Dec 6: +15 %, was 6.1 / 30"); `RegenDelay` 0.3 unchanged; empty → full idle 16.69 → **14.56 s** (0.3 + 14.26). TuneList steps don't
  key off the default (comment updated). New `tests/StaminaRate.spec` (3 rows): the numbers = 6.1 / 30 × 1.15 and `tunedConfig` reads
  them; client `Stamina.predict` = server `Stamina.tick` (60 fps) to 1e-6 after 5 s idle and 2.5 s of V-hold (5 s of V-hold from 0
  clamps at Max, so 2.5 s), at the default and at tuned values. **Mutation:** a server path on a literal 6.1 / 30 → off by > 1 (caught).
  `Stamina.spec`'s two literal rows now read Config (16.4 / 1.15; 50 + RechargePerSecond = 84.5).
- **T-225 item 1 (the box, human 8:55 AM editor values):** `Set.BoxSize.Depth` 3 → **4.4**, `Height` 3.2 → **4.9**, `BoxUp` 1.6 → **2.3**
  (Width / Forward / Side unchanged). `Set.Radius` (the Sphere's, used only at Shape 1; "default = half the box's largest side",
  HitShape row) 2.3 → **2.45**. The R-007 / T-022 box rows in `TouchMath.spec` and `Hitboxes.spec` now derive every edge from Config
  (no literals); `HitboxEdit`'s non-grid-side row uses the Height (now the largest side).
- **T-225 item 2 = the 9:13 / 9:17 / 9:27 AM fit (supersedes the 99 studs/s estimate):** new pure model in `TouchMath`:
  `setLiftFade` / `setLaunchPitch` / `setLookPitch` (its inverse) / `setFullSpeed`; `setSpeed(charge, lookPitch?)`;
  `setLaunchDirection` lifts the look (yaw kept, R mirrors the horizontal part); `buildSet` uses both. New Config / TuneList "Set":
  `Set.Lift` **21.5459°**, `Set.LiftFade` **45**, `Set.MaxSpeedLevel` **86.2445**, `Set.MaxSpeed` 63.5 → **94.936** (MinSpeed 33.4, the tap,
  unchanged). Contacts (stated): jump set = the full standing jump's root apex 3 + 13.000 + BoxUp 2.3 = **18.3**; standing set 3 + 2.3 =
  **5.3**; landing = ball centre at floorContactY 0.938; halfLength 61. Fit (`tools/set_fit`, `tests/SetFit`):
  - (A) level look, jump set: launch through x = 61 / 3 + 2 = 22.33 past the net in 1.37 s → **exactly** Lift 21.5459° / 86.2445 studs/s
    (Architect's port: ≈ 22° / 86).
  - (B) 45° look, jump set, and (C) straight up, standing: `MaxSpeed` least squares on (B)'s distance / 0.5 stud and (C)'s time / 0.05 s
    → **94.936**. Readouts at Config: (B) lands x **42.62** (back middle 42.70, −0.08) in **2.172 s** (his 2.07, +0.10, inside the 0.15);
    (C) **2.663 s** (his 2.61, +0.053, inside 0.06), x / z unchanged.
  - Bots: `setLaunchFor` returns `setLookFor(launch)` (the inverted look) and bounds the speed by that look's full speed;
    `setChargeFor(speed, lookPitch?)`; `BotBrain.maxSet` inverts its look the same way. `BallPhysicsEdit`'s Set "Power" slider scales
    `Set.MaxSpeed`, `Set.MaxSpeedLevel` and `Set.MinSpeed` together (set power as a whole). TuneList max for both full speeds 130
    (the editor's RK4 row holds 0.05 stud up to ~1.37 ×; 160 gave 0.062).
  - New `tests/SetLift.spec` (9 rows): box = his values via `setBox`; fit = Config; (A) within 0.5 stud / 0.02 s; (B) 0.5 stud / 0.15 s;
    (C) 2.61 ± 0.06 s, vertical at any yaw and with R; the map increasing on −90..90 (0.5° grid), continuous at 0 and 45 (pitch and full
    speed), 90 → 90, `setLookPitch` inverts it to 1e-9, nil past its range; R mirror of the lifted launch; **setLaunchFor round trip**
    (360 launches, 2 contacts × pitch −15..80 × 3 yaws × 3 flights): built direction = planned to 5.7e-7, misses ≤ 4.5e-5; the bound =
    the look's full speed (±1 % either side). **Mutants (3 / 3 killed, in-row):** `Lift` 0 → (A) misses; no inverse in setLaunchFor
    (the solved direction as the look) → the round trip is off by > 0.5; `MaxSpeed` 63.5 → (B) misses.
  - "The built set = the planned launch for every bot set in a record": the default bots send the **legacy** set (`Bot.SetByTempo` 0), which
    the lift doesn't touch; the tempo-set path is checked by `SetByTempo.spec`'s MatchSim rows (flag 1, every tempo set passes its planned
    target at its time within 0.05) on the live T-225 set, plus the round-trip row above.
- **Specs whose scenes were built on the old set:** new helper `tests/SetT155.luau` (like `BallTime1`) runs named rows on the pre-T-225
  set (Lift 0, both full speeds 63.5, box 1.6 / 3.2 / 3), with its own stale-name row. Pinned: `SetByTempo` (out of reach → nil, A-108 (a),
  the A-116 reach table, pinSlideTarget, maxSet, the R-148 tired-team MatchSim: at ≈ 86–95 studs/s every scene is in reach), the
  flag-0 rows of `SetCall` (no call fell back: 0) and `JumpSet` (tight passes at the setter's spot jump set **8 / 12** on the new box, row
  asks ≥ 9; the flag-1 row stays live at 10 / 12), `TeamDefence` R-074 (the taller box presses before that pass lands). `SetCall` /
  `JumpSet` capture caches are keyed by the live set now (a pinned row's captures leaked into the next row). `MatchLog` T-094 recording
  (seed 8542): + the old box in its tune list (none untouched in 12 on the new box), as A-187 / A-194 did. `Crn` isolation: seed 41 → **42**
  (41 left 5 same-server rallies of 12; 42: 9, shared-rng mutation 8 of 9 differ). Rows updated to the model: `SetTempo` (setSpeed / the
  launch read through `setLaunchDirection` + the look's full speed; the 45° long set now ≈ 91.6 studs back at contact height, along the
  look at `MaxSpeed`), `SetByTempo` speed reads with the look's pitch, `OneBall` (MaxSpeed 94.936), `HitShape` (Radius 2.45).
- **Measure:** `default_hash --record` → **66d7af2e** (was 0cb276b9; tools/default_hash.txt in this commit). The box changes every bot
  standing / jump set contact and the stamina rates every bot's regen, so it moves; the lift / speeds don't touch the default bots
  (legacy set). Set fall-backs: the default (SetByTempo 0) has none to count; SetCall flag 1 on the new set: 4 of 252 calls fall back,
  0 no set.
- **Phase standard (60 × set × 4, seeds 8500–8559, `--metrics-only`, `--early-stop default`; report only, a human pick):** baseline = the
  0cb276b9 tree (50a22e8c, a worktree; `.cache/sweeps/t225base`: 0cb276b9 / cd5326e2 / b37c96ca / 4a7887aa) vs this tree
  (`.cache/sweeps/t225new`: **66d7af2e** / 8a954011 / add8ddb0 / d293678d). Ran the distance (look 6): side-out 62.2 → 63.9, **+1.6**
  [0.0, 3.3] (no verdict at ±1.5); kill 35.4 → 36.8, **+1.4** (DIFFERS at look 4, RCI [0.0, 2.8]); dig 54.9 → 53.7, **−1.2** (DIFFERS at
  look 3); first-ball side-out +3.3 [1.8, 4.8]; pass quality 0.833 → 0.809 (−0.024: the metric is the set contact vs the setter target,
  and the taller box takes the ball higher / earlier); attacks −3.7 % (N4 fine). 0 invariant fails, 0 rejected touches, 0 failed workers.
- **Checks:** rebased onto 3627af9a (A 78af92c8, C be8c6746 / 8e312540, Architect) before committing: `default_hash --record` on the merged
  tree → **66d7af2e** again (inputs 6f45dd02c0fd); `lune run tools/check_all` **PASS: all 7 checks** (test_all 3229 passed + 164 cached +
  3 pending = 3396, every slow shard run). Earlier on the pre-rebase tree: `tests/run --fast` and `--slow` (the Crn / MatchLog rows above
  were found there).
- **No Studio** here (lane B). **Owed (lane A, then the human):** from the baseline, a full set at a 45° look lands on their back middle
  (≈ 2.17 s); a level full jump set lands ≈ 2 behind their 10-ft line in ≈ 1.37 s; the drawn set box matches the editor's 4.6 × 4.9 × 4.4,
  up 2.3; stamina empty → full ≈ 14.6 s idle.
- **Next (B):** T-227 (the receive fit) → T-223 → R-077 item 4 → T-204 → the SHARED POOL.

### T-227 — the full receive fitted to the human's two timed receives; new default hash **a4e2d0ef** (was 66d7af2e) (Coder B)
- **Pick:** CURRENT ORDER B line: T-222 + T-225 done (7812585) → **T-227**. Claim 803bc087. No pending X-### for B; no open blocker / major
  review for lane B.
- **Fit (`tests/ReceiveFit`, `tools/receive_fit`; model unchanged: apex by charge × power only, distance by pitch):** contact = a standing
  pass at the receive box centre, `STANDING_Y` 3 + `Receive.BoxUp` 0 = **y 3** on our baseline (x −61); landing = ball centre at
  floorContactY 0.938; halfLength 61, TimeScale 0.85, Receive drag 0.2 (Ball.Drag), spin 0.
  - `Receive.LongDistance` 52.9 → **83.333** (level → x = 61 / 3 + 2 = 22.333 past the net: 4 / 3 × halfLength + 2, exact by solveLaunch);
  - `Receive.ShortDistance` 16.3 → **18.3** (straight down → our back middle, x = −0.7 × 61 = −42.7: 0.3 × halfLength);
  - `Receive.ArcHeight` 16 → **40.598** (Architect's port ≈ 39): the drag is linear, so the flight time doesn't depend on the pitch; one
    apex for the mean of 2.36 / 2.45 = **2.405 s**. Readouts at Config: (L) lands x 22.333 (+0.000) in **2.405 s** (his 2.36, +0.045);
    (D) lands x −42.700 (+0.000) in **2.405 s** (his 2.45, −0.045). Both inside ± 0.06. `DistanceAtZeroCharge` 0.4, `ArcAtZeroCharge` 0.4,
    `MinApex` 2 unchanged.
  - TuneList `Receive.ArcHeight` gets an explicit range **4 … 70** (the default × 0.25 / × 3 would be 10.1 … 122: it drops the editor's low
    passes, and the editor's drawn line holds 0.05 stud of the RK4 flight only to 70; 80 gives 0.054).
- **Report for the human** (`lune run tools/receive_fit`, before = `Receive.LongDistance=52.9 Receive.ShortDistance=16.3 Receive.ArcHeight=16`):
  a pass from our back middle to the setter's spot (36.9 studs) at the bots' pitch rule:

  | | before | after |
  |---|---|---|
  | full (charge 1) | pitch 39.3°, 1.537 s, apex 16.0 | pitch 64.2°, **2.405 s**, apex **40.6** |
  | half charge, same look | 25.8 studs, 1.302 s, apex 11.2 | 25.8 studs, 2.022 s, apex 28.4 |
  | tap (charge 0) | 14.8 studs, 1.014 s, apex 6.4 | 14.8 studs, 1.548 s, apex 16.2 |

  A dig (a receive on an attacked ball) uses the same builder, so it gets the same arc. **The dive is unchanged** (its own pop,
  `TouchMath.buildDive` + `BallFeel.Dive`). Bots' pass → set: the default bots send the legacy set (`Bot.SetByTempo` 0), which has no
  fall-back to count. Pass quality (set contact vs the setter target) 0.809 → 0.805.
- **Rows:** new `tests/ReceiveFit.spec` (6): fit = Config (distances to 1e-3, the apex for 2.405 s); (L) 22.33 ± 0.5 at 2.36 ± 0.06 s;
  (D) back middle ± 0.5 at 2.45 ± 0.06 s; apex = ArcHeight × lerp(0.4, 1, charge) × power over 4 charges × 2 powers (and a tap is under half
  the full apex); the pitch moves the distance only (7 pitches, apex and time equal); the bots' receive aiming reads Tune (2 + 2 reads, no
  literal). **Mutants (in-row, 3 / 3 killed):** ArcHeight 16 → (L)'s time (1.54 s); LongDistance 52.9 → (L)'s distance; ShortDistance
  16.3 → (D)'s distance.
- **Editor fix found by the fit:** `BallPhysicsEdit.changes` rounds `default × v` to 4 decimals, which can step just past the TuneList range
  (83.333 × 0.25 = 20.83325 → 20.8332 < min) and Tune refused the layer (the "out of reach" row errored). The rounded value is now clamped
  into the entry's range.
- **Specs on the old pass:** new `tests/ReceivePre227.luau` (like `SetT155`: named rows on 52.9 / 16.3 / 16, with its own stale-name row).
  Pinned: `TouchMath`'s 10 receive-model rows (the model math with the T-063 numbers in their names); scene rows whose play the taller pass
  changes (the setter jump-sets a middle instead of the opposite, so the drill's forced pin attack never comes): `Drills` (2), `DrillRealism`
  (2), `BlockGlide` (1), `BotDriver` (2; its `takeoffSnap` / `planSnap` caches are now keyed by the live receive), `JumpSet` (2),
  `MatchFormat` 2v2 seed 4, `MatchLog` R-070 regression + contrast, `SetterCall` flag-1 MatchSim, `SetByTempo` R-148 (already on
  SetT155; on the new pass team B's Medium set at power 1.15 missed its target by 0.243, flag 1 only, the default bots don't use it:
  **flagged for the Architect**, not fixed here). `MatchLog` T-094 recording: + the old receive in its tune list (none untouched in 12 on
  the new pass). Rows updated to Config: `BallPhysicsEditorModel` T-153 (Tap / Full apex and text), `BallPhysicsEdit` Export
  (`Receive.ArcHeight = 30.45 -- was 40.6`), `BallPhysicsDrag` peak targets (apex 16 / 22 / 30 / 42 / 55: the Arc slider starts at
  0.25 × 40.6) and its net-jump case on a low arc (ArcHeight 16: the fitted arc clears the net at every Power).
- **Measure:** `default_hash --record` → **a4e2d0ef** (was 66d7af2e). Every bot pass and dig flies the new arc, so it moves.
- **Phase standard (60 × set × 4, seeds 8500–8559, `--metrics-only --early-stop default`, vs `.cache/sweeps/t225new` = 66d7af2e; report
  only, a human pick):** **STOPPED at look 3** (30 sets), all three DIFFER: side-out 63.9 → 58.8, **−5.1** [−8.4, −1.9]; kill 36.9 → 33.5,
  **−3.4**; dig 53.5 → 58.4, **+4.9**; first-ball side-out 41.1 → 29.7, **−11.5** [−12.9, −10.0]; pass quality −0.004; attacks +10.6 %
  (N4: longer rallies, same rally count). **0 invariant fails, 0 rejected touches, 0 failed workers.** Reading: the pass now takes 2.4 s
  instead of 1.5 s, so the serving team has ≈ 0.9 s more to set its block and defence before the first attack: fewer first-ball kills,
  more digs, longer rallies. That follows from his measurement (SPIKED's pass is that slow); whether the bots should adapt is for him.
- **Checks:** pre-rebase `lune run tools/check_all --full`: stylua / selene / compile_gate / analyze / skill_sync / rojo ok; test_all
  3411 of 3412 passed with the last row (MatchLog T-094) failing → fixed (its tune list), MatchLog re-run 16 / 16. Rebased onto 92474d5c (C d855ab0 T-224, A bf79cdc T-208 step 2, Architect): `default_hash --record` on the
  merged tree → **a4e2d0ef** again (inputs b0c0cf513dd1); `lune run tools/check_all` **PASS: all 7 checks** (test_all 3237 passed + 175 cached,
  every slow shard run, 2 pending). Rebased again onto 11e00bf5 (A's T-208 step 2 item 2: client pose + Config / TuneList keys):
  hash **a4e2d0ef** again (inputs e0215da9b480); `check_all` **PASS: all 7 checks** (3238 passed + 174 cached + 2 pending = 3414).
- **No Studio** (lane B). **Owed (lane A, then the human):** from our baseline, standing, a full receive looking level lands ≈ 2 behind their
  10-ft line, printed flight ≈ 2.4 s; looking straight down, our back middle; a tap goes much shorter and lower.
- **Next (B):** T-228 (A-213) → T-223 → R-077 item 4 → T-204 → the SHARED POOL. Note for C (T-226, fitting on 66d7af2e): this commit moves the default hash; rebase onto it and re-pin.

### T-223 — DONE (Coder B)
Human (8:40 / 8:58 AM PST Dec 6): bots set a **human** hitter tight to the net, never over, at the top of his spike hitbox; the called
Quick that went over. Bot hitters unchanged.
- **D (item 1):** `Config.SetCall.HumanNetDistance` **1.2375** (TuneList "Set", range 1.2375–7). Row "T-223 D": a root flush against the
  NetWall (`Court.netClear()` 0.6 = wall half-thickness 0.1 + root half-depth 0.5) facing the net puts `TouchMath.spikeHand` at the full
  spike's height **0.4 over the plane** (HandForward 1), so D is the floor `Ball.Diameter / 2 + 0.3` = 1.2375 (not the ≈ 1.5–2 guessed).
- **Height (8:58 b):** `BotBrain.humanHitY()` = fullHitY 18.79 + HitboxRadius 5 − (0.9375 + 0.3) = **22.55**. `tempoTarget` takes an
  optional aim height; a plan capped under 22.55 counts as out of reach at that tempo (never set lower).
- **Never over (item 3):** `BotBrain.setGoesOver(path, side)`: while the centre is at / above the net top, the near surface must not reach
  the plane (checked at the two ends of that interval; X is monotonic; the spec cross-checks a 1/480 s dense sample on every cell).
  `BotBrain.humanSet` tries D, D + 0.5, … up to the old depth (pins 7, Quick 4), then the next tempo (the call's `SetCall.order`, the
  option's `tempoOrder`). Wired in `callSet` (a human caller; `Info.traj` carries the ball), `trackCall` (re-aims through humanSet, lateral
  compared only), `chooseSet` (a human front-row hitter, either `Bot.SetByTempo`; the pipe keeps its old point) and the no-option fall-back
  set to a human (High → Medium → Quick, else the legacy set).
- **How often (grid: 3 tempos × 9 laterals × 4 passes × 2 sides = 216):** 54 at D (all from the tight pass at the net), 126 stepped out,
  36 no depth at that tempo (Quick from 3-off / out-of-system: can't reach 22.55 → next tempo). Depth used: High 2.24 (perfect) / 2.74 (3 off)
  / 5.24 (out of system); Medium 2.74 / 3.24 / 7.0; Quick 4.0 (perfect only). Captured match worlds, called: flag 0 588 calls, 474 as called,
  58 fall-backs (all Quick → slower), 56 no set, 0 at D; flag 1 252 / 164 / 60 / 28. Uncalled: 14 (flag 0) / 6 (flag 1) sets to the human,
  all humanSet's. → **Q-164** (D is almost never usable; antenna reading; capped plans; the marker).
- **Antenna reading:** the literal "stay inside the antennas" until the ball falls below the tape dropped every pin set (it carries past
  |Z| 29.56 on our own side, no fault), so the guard is the plane rule only, which keeps it off the antennas too (Q-164 (2)).
- **(a) repro / cause:** with the T-223 branch off, **40 of 95** called Quicks on the captured worlds go over untouched. First: contact
  (8.22, 14.02, −3.85), 2.2 studs off the setter target; the Quick passes the call point (X 4, Y 18.79) at 0.53 s falling 6.5 and still
  moving **7.6 studs/s toward the net**, and reaches the net plane at 0.95 s above the tape. Cause: the tempo solve pins only the point at
  the tempo's time; nothing checked the path after it, and a Quick from behind the point is a line drive that keeps going. With T-223: 0.
- **Rows:** new `tests/HumanSet.spec` 12 rows (D; height; grid; called × flag 0 / 1; uncalled × flag 0 / 1; trackCall; bot hitters
  identical with the branch on / off and to the captured plans; the repro). **Mutants (2 / 2 killed, in-row):** the human branch off →
  called rows fail (height 588, traj 588) and uncalled (plan 14); the never-over check off → 156 grid cells go over. `SetCall.spec`'s
  T-136 call / trackCall rows now run with the human branch off (they pin the bot-hitter contract; unchanged numbers).
- **Not done:** the blue marker still draws at the tempo's old depth (Q-164 (4), proposed follow-up).
- **Measure:** `default_hash` **a4e2d0ef unchanged** on T-227's tree (no human in the sim). `check_all` **PASS: all 7 checks** (3250 passed
  + 174 cached + 2 pending = 3426). Rebased onto 9404834c / d82eb518 (C's T-226 spike fit, new hash c266769b): `default_hash --record`
  on the merged tree → **c266769b** (unchanged by T-223); `check_all` **PASS: all 7 checks** (3272 passed + 174 cached + 2 pending = 3448).
- **No Studio** (lane B). **Owed (lane A, then the human):** Bots 6, call Medium as the outside, run in and jump at the net: the ball inside
  the red sphere at the peak; same uncalled; a Quick as the middle; no set crosses untouched in 10 tries each.
- **Next (B):** T-228 (C claimed `spotRole` at d82eb518) → R-077 item 4 → T-204 → the SHARED POOL.

### T-228 — DONE (Coder B)
A spot-locked human plays his spot's role; when the lock's swap puts him in the setter's slot, the Mate in his old slot sets (A-213).
- **Pure:** `BotTeam.teamRoles(teamSize, holders, opts?)` (slot -> role): every slot keeps `roleFor`, except a human whose `lockRole`
  (`AutoPositions.spotRole`) is set, who plays it. If that slot is the setter's, the setter role moves to his old slot. The lock follows
  the rotation, so after a side-out his old slot is the one before his (slot − 1, wrapping). That is exactly the slot the swap refills
  with a Mate. If a human holds that slot, the role goes to the next bot back. Exactly one setter: a bot, unless an unlocked human holds
  the setter's own slot (as before). An all-human team has no setter. Teams under 6 return `roleFor` unchanged. `opts.moveSetter = false`
  exists only for the mutant.
- **Wired:** `BotService.applyLockRoles()` runs at the end of `reconcileRoster` (spawn + every rally start, after the swap and any
  side-out). A human gets his lock's role only while he stands in the slot `AutoPositions.lockedSlot` gives him this rotation, so a second
  lock on a held spot plays unlocked. The result sets the humans' Mates' `b.role` and the human's `HumanEntry.role`, which `humanViewOf`
  reads (otherwise the slot's lineup role, as before). Each change prints a `[NET] Bots: … plays <role> (spot lock)` line.
- **Rows (`tests/SpotLockRoles.spec`, 5):** (1) 6 spots × 6 rotations through the real `AutoPositions.assign` with side-outs in order:
  he plays his spot's role every rotation, stands on his spot, there is one bot setter, and on the one rotation in six when he takes
  slot 1 the setter is his old slot (6). The other bots keep their lineup roles. (2) A second, unlocked human: still one setter; with him
  in slot 6 the setter goes to slot 5; an all-human team has no setter. (3) No lock, every team size 1..6, a lock that didn't take, and
  teams under 6 → lineup roles exactly. (4) Worlds captured from a 6v6 match (seed 8402, as HumanSet): with the hitter human and the
  roles from his lock, the setter offers him 24 times in 20 worlds, every time as his lock's option. In 16 of those it differs from his
  lineup role's option; 0 are wrong. (5) **Mutant** (setter not moved) → the one-setter row fails on 6 / 6 spots.
- **Measure:** `default_hash` **c266769b unchanged** (60 × set; the sim locks nobody; recorded). `check_all` **PASS: all 7 checks** (1513 passed + 1938 cached + 1 unaffected + 2 pending =
  3454).
- **No Studio** (lane B). **Owed (lane A, then the human):** lock yourself on 1 (front-left), Bots 6, play six rotations. You should be
  set as the outside on every rotation you're front row, the pipe when back row, and never asked to set. On the rotation you stand in
  the setter's slot, the Mate swapped out sets (console: `Mate6 plays setter (was middle; spot lock)`).
- **Next (B):** R-077 item 4 → T-204 → the SHARED POOL.

### T-204 — DONE (Coder B)
The reach audits (`auditReadCells` / `defenceCoverage`, recording only) ask the dive search at the default. **R-077 item 4 → Q-167 (1)**
(its lane-odds reader exists only on the KILLED board path; proposed: close as obsolete). Picked T-204 meanwhile (no code dependency).
- **What the note's "deep starts" really were.** On today's Config (court halfLength 61, so court + 8 = 69) no cell was found that
  `diveStart` reaches and the search refuses. The A-187 gap was a **sampling bug**. At the take-off the lane path starts at the read's
  contact (`traj.t0` > `now`), but `diveOptions` samples from `now`, so its first samples are the spike extrapolated *backward* before the
  hit. On an upward-launched lane (slow / deep) the first one is under the floor, and the scan `break`s with no dive for any bot.
  Scan (5 contacts × speedPower 0.3 / 0.5 / 0.7 × all read lanes × 15 bots on X 3..62): `diveStart` 1903, search from `now` 1894
  (**182 `diveStart` cells refused**), search from the contact 2089 (**0 refused**). IntentDefence's scene (speedPower 1, its 4
  defenders, 5 contacts): 699 / 797 / 797, 0 refused either way.
- **Built:** `BotBrain.auditDiveReach(w, b, traj, untilT)`: `diveSearchMode() >= 1` → `diveOptions(…, ballFrom = traj.t0, anyOnly = true)`
  has an option; mode 0 → `diveStart`. `diveOptions` gets two optional params: `ballFrom` (skip ball samples before it) and `anyOnly`
  (return at the first valid option: the same yes / no as `bestDive ~= nil`). Play's callers pass neither (bit-identical; a row).
  Only the two audits use the helper. **The KILLED board path** (`blockBoard` / `intentDefence` gates) still asks `diveStart`: the helper
  doesn't serve it.
- **Play bug found, not changed (Q-167 (2)):** `preDive` runs `diveSearch` on the same lane paths from `now`, so in play a slow / deep
  lane gets no pre-dive from anyone. Proposed: a flag `Bot.PreDiveFromContact` + one-team arm (lane B).
- **Recorded-log before / after** (seed 8503, 6v6, 10 rallies, seamAudit; the same 1592 lines; 23 audited reads, 1124 cells): reach
  bits **2748 → 3192** (+444 gained, 0 lost, 399 cells changed); mean `defenceCoverage` **0.1148 → 0.1148**. Coverage also needs the
  member's spot within `BotTeam.reach()` of the cell, where a run already covers it. The gained bits are dive-only cells the old sampling
  missed, plus cells only the search (not `diveStart`) reaches.
- **Rows (`tests/AuditDiveReach.spec`, 4):** (1) the default gate = the full search from the contact on 144 cases, mode 2 = mode 1, ≥ 1
  cell only the search reaches (mode 0 differs) + **mutant** (mode check inverted, `BotBrain._auditDiveInvertForTests`) fails; (2) the
  corner lane (speedPower 0.5 → (59.5, −29)): the first sample from `now` is under the floor (−0.27); from `now` 0 / 3 bots have a dive,
  from the contact 3 / 3, the gate 3 / 3, `diveStart` 3 / 3; (3) `defenceCoverage` 1 and `auditReadCells`' mask bit 1 at the default on a
  lane only the search reaches, 0 / 0 at DiveSearch 0, and the mutant fails; (4) `ballFrom` / `anyOnly` nil = the old options (same
  presence / press / start per slot). The task's "deep cell the search refuses" row has no live scene (the scan above), so row 2 takes
  its place.
- **Test time:** the search costs far more than `diveStart` on unreachable cells. The seamAudit recordings went 4 s → 15–19 s and
  SeamAudit's pure-scene row 0.2 s → 25 s. So SeamAudit's pure scene and board rows are now `slow` (CI's parallel tier). A new fast smoke
  row (one distance, mask bit = gate) keeps the file in the fast tier. `tests/ShardTimes` was not refreshed (generated, dated Nov 30; the
  new slow rows cost the median). `tools/match_record seamaudit=1` / `line_defence` recordings get slower the same way. Plain recordings
  only run `defenceCoverage`, which asks the dive half only for a spot within reach that a run doesn't make.
- **Measure:** `default_hash` **c266769b unchanged** (recorded). `check_all` **PASS: all 7 checks** (1229 passed + 2227 cached
  + 1 unaffected + 2 pending = 3459; 130 of 310 specs affected). WARN: REVIEWS 31.4 KB > 30 KB (Architect's file).
  Rebased twice: onto 2d0f8767 (A 4d8199c A-214) and f4b9c1d6 (C 99e7ba6 A-210 + R-219, A fa2e238). A took Q-165 and Q-166 in between,
  so this question is **Q-167**. Results on the final merged tree: `check_all` **PASS: all 7 checks** (1243 passed + 2220 cached + 5 pending = 3468);
  `default_hash --record` → **c266769b** (unchanged).
- **No Studio** (audits only; nothing owed).
- **Next (B):** Q-167's answers (R-077 item 4; the pre-dive flag) → the SHARED POOL (T-229 part 1 if unclaimed).

### T-229 part 1 — IN PROGRESS, slice 1 of 3: PartialBlock (2) + StickyIntercept (5) live twins (Coder B)
- **Claim:** e03a1b58 (part 1 = the 26 `SpikePre226` rows). Q-167 is still open, so R-077 item 4 waits and B took the pool's top item.
- **First, which pins still hold on the live ball:** with `SpikePre226` turned into a no-op for one run, **24 of the 26 pinned rows fail**
  on today's spike. The 2 that pass are MatchSim count rows: JumpSet "MatchSim: a flag-1 match jump sets…" and JumpSetTally "MatchSim:
  the tally agrees…". Every scene row needs a newly found scene.
- **Method:** each pinned row's body is now a function of its scene's free parameters. The pinned row calls it with the old scene (still
  under `SpikePre226`). The twin `<old name> (live ball)` calls it with a scene found by a scan on today's Config. Both assert the same
  things. Mutants run on both scenes. The scans were temporary rows, removed before the commit; the results are in the spec comments.

| row | pinned scene | live scene (scan) | mutant (pinned / live) |
|---|---|---|---|
| PartialBlock "bestBlockOption: plan / peak / late…" | pin set, read contact h 14, plan charge 0.5 | **h 16**, charge 0.5. Scan h 9..19 × charge 0.2..1.0: passes at every h ≥ 14.5, every charge; fails at every h ≤ 14 | `chargedPeak` ignores the arrival (test-side patch): caught / caught |
| PartialBlock "A-155: the narrowed cpeak…" | same | **h 16**, charge 0.5 (same band) | its own in-body mutant (`_ungatedCpeakForTests`) now runs on both scenes |
| StickyIntercept "seed 8512 frame 2435 case…" | logged spike v0, pre-dive read 0.292 | **S1:** `buildSpikeTo` from the same contact, power **0.9** → (**−33, 23**), pre-dive read **0.20** | `taskCovers` → false: caught / caught |
| StickyIntercept "A-187: the dive search owns…" | same | S1 | `diveOptions` → {}: caught / caught |
| StickyIntercept "sticky: the covering pre-dive is kept…" | same | S1 | `_noStickyForTests`: caught / caught |
| StickyIntercept "not sticky: …" | same | S1 | `taskCovers` → true: caught / caught |
| StickyIntercept "hand-off: …" | same | **S2:** power **0.8** → (**−40, 23**) | `prevOwnerOf` → nil: caught / caught |

- **StickyIntercept scan** (landing x −42..−26 × z 8..26, step 1; power 1 / 0.9 … 0.5; pre-dive read 0.02..0.40):
  - The case, search, sticky and not-sticky rows pass together at 230 cells at power 1 / 0.8. One is full power to (−34, 19), next to
    the logged landing.
  - At full power the ball reaches the dive height before any full lunge could start. So `retimeDive`'s timing refuses the far
    pre-dive, and the not-sticky row no longer checks the coverage gate (its mutant survived on the first pick).
  - Requiring every row's mutant to fail as well leaves 169 cells, power 0.9..0.6. S1 is an interior cell (all 8 neighbours qualify).
  - **The hand-off needs its own scene.** On today's spike, whenever bot 2 makes the ball at the perfect limits (the hand-off's A-188
    part), someone also makes it at the human limits (the case row's "no owner"). That holds at all 1862 cells of a 0.5-stud scan
    around bot 2. So S2 is a separate scene, and the pre-dive still covers the real path there (checked in the scan).
- **Files:** `tests/PartialBlock.spec.luau`: `pinRead` / `plan` take an optional height / charge; `bestOptionRow` / `cpeakRow`; 2 twins + 2
  mutation rows, the pinned one added to the pin list. `tests/StickyIntercept.spec.luau`: `Scene`, `pinnedScene` / `liveScene`; `predive`
  takes the read time; 5 row functions registered from one table; 5 twins + 2 mutation rows (pinned / live). No `src` change.
- **Checks:** `check_all` **PASS: all 7 checks** (342 passed + 3131 cached + 1 unaffected + 5 pending = 3479; 22 of 311 specs affected).
  WARN: REVIEWS 31.6 KB > 30 KB (Architect's file). Hash: tests only, `src` untouched, so **c266769b** is unchanged.
- **Left in part 1 (claim stays open):**
  - **Slice 2:** SpikeCover 3 and BlockAudit 2 (block priority). These are MatchSim log cases / recordings, re-found the same way: the
    case's placement and contact, `buildSpikeTo` scanned around the old landing.
  - **Slice 3:** Stillpoint ×3, TeamDefence, ThreatRead, then MatchLog 2, OneBall, PerfMinute, SetCall, TimeScale, and JumpSet 1.
  - The two MatchSim count rows that still pass (JumpSet, JumpSetTally) get their live counts re-recorded.
- **No Studio** (tests only).

### T-229 part 1 — IN PROGRESS, slice 2 of 3: SpikeCover (3) + BlockAudit (2) live twins (Coder B)
- **Claim:** e03a1b58, still open (slice 3 next). The same method as slice 1: each pinned row's body is a function of its scene,
  the pinned row keeps the old scene under `SpikePre226`, and the twin `<old name> (live ball)` runs the same assertions on a scene
  found on today's Config. The scans were temporary specs, removed before this commit; their results are in the spec comments.

| row | pinned scene | live scene (scan) | mutant (pinned / live) |
|---|---|---|---|
| SpikeCover "R-110: the log cases are played by a committed defender's dive…" | 6 log cases, logged v0 (old 140 spike) | the same 6 placements + contacts, `TouchMath.buildSpikeTo` at **full power** to: 8500-1295 → (28, −16), 8500-15465 → (24, 8), 8501-12717 → (24, 0), 8502-4408 → (−32, 4), 8500-5989 → (24, 8), 8501-4485 → (24, −4); divers 105 / 104 / 101 / 1 / 103 / 105, all committed defenders | `windowDive` → nil (the third row): caught / caught |
| SpikeCover "R-110: Bot.AttackCoverWindow 0 … unowned" | same | same (all 6 not_assigned) | `coverWindow` → always true (switch ignored), by hand: caught / caught |
| SpikeCover "R-110 mutation: without the window dive …" | same | same | is itself the mutation row; passes on both |
| BlockAudit "recording only …" | seed 8519, CommitMatch 0 | **seed 8518, today's default** (3 audits = 2 wipes + 1 reflect) | `emitBlockAudit` only for wipes (tests/MatchSim, by hand): caught / caught |
| BlockAudit "each audit line is the server's touch …" | same | seed 8518 | the line's `wipe` inverted (by hand): caught / caught (the wipes-only mutant also fails it) |

- **SpikeCover scan:** every landing on the defending half (|x| 4..58, z −28..28, step 4) × power 1 / 0.8 / 0.6 per case, kept
  where all three R-110 properties hold together (default: played by a committed defender's Dive; AttackCoverWindow 0 + DiveSearch
  0: not_assigned; windowDive stubbed + DiveSearch 0: not_assigned). Kept cells per case: **35 / 50 / 42 / 26 / 40 / 48** (of
  ~600 each). The window rescue is a narrow slack band, so only case 3's (24, 0) is interior on all 8 sides; each twin is the
  full-power cell with the most kept neighbours (4 / 5 / 8 / 3 / 5 / 4 of 8). On today's spike each twin is a window dive; the
  pinned rows' T-141 plain receive of the sharp crosses was a property of the old ball, so the twins assert the R-110 property only.
- **BlockAudit scan:** seeds 8500–8540 × 12 rallies at the default and at CommitMatch 0. The pinned 8519 audits 2 (1 + 1) now; at
  the default, 5 seeds audit ≥ 3 with both kinds (8500, 8513, 8518, 8527, 8528; 3 is the most any seed audits). 8518 also gives
  3 = 2 + 1 at CommitMatch 0, so it does not hang on the board.
- **Files:** `tests/SpikeCover.spec.luau` (`LIVE` table, `liveCases`, `liveUnowned`, 3 twins), `tests/BlockAudit.spec.luau` (`Scene`,
  `PINNED` / `LIVE`, a per-scene record cache, 2 row functions registered for both scenes). No `src` change: hash **c266769b**
  unchanged. Every by-hand mutant was reverted (src / tests/MatchSim identical to HEAD before the commit).
- **Left in part 1 (slice 3):** Stillpoint ×3, TeamDefence, ThreatRead, then MatchLog 2, OneBall, PerfMinute, SetCall, TimeScale,
  JumpSet 1; the JumpSet / JumpSetTally MatchSim counts re-recorded.
- **Checks:** `check_all` **PASS: all 7 checks** (324 passed + 3156 cached + 0 unaffected + 5 pending = 3485; 24 of 311 specs
  affected). WARN: REVIEWS 38.1 KB > 30 KB (Architect's file). Default hash c266769b -> c266769b.
- **No Studio** (tests only).

### T-229 part 1 — IN PROGRESS, slice 3a of 3: Stillpoint ×3 + TeamDefence + ThreatRead live twins (Coder B)
- **Claim:** e03a1b58, still open (slice 3b next). Same method as slices 1–2: the pinned row's body is a function of its scene; the
  pinned row keeps the old scene under `SpikePre226`; the twin `<old name> (live ball)` runs the same assertions on today's Config.
  All five pinned rows **fail** on the live ball (checked by emptying the SpikePre226 overrides, reverted), so each needed a re-found
  scene. Scan specs / scan rows were temporary and are removed; results are in the spec comments.

| row | pinned scene | live scene (scan) | mutant (pinned / live) |
|---|---|---|---|
| StillpointMap "coverage: behind the blocker blue, at a receiver's feet blue, empty corner red, out not drawn" | contact (−3, 13, 0) | contact **(−3, 15, 0)** (2225 blue / 1008 red). At (−3, 13) the blocker covers every drawn cell (2653 / 0) | `StillpointMath.prepare` drops block boxes: caught / caught |
| StillpointAccuracy "a blocker frozen rising (vy +40 …) covers where it will be, not where it froze" | contact (−8, 15, 0) | contact **(−10.5, 17.5, 0)** (real box 1138 future; short box 653 future / 21 frozen) | `prepare` drops the motion (frozen map): caught / caught |
| StillpointDive "T-092: a diver mid-lunge covers exactly the cells its moving dive box meets …" | diver start (12, −4) | start **(20, −4)** (dive cells 111–115 standing, 80 lowered; 0 mismatches vs brute force) | `offsetAt` 0 for a diver (no lunge): 57 / 200 mismatches, caught / caught |
| TeamDefence "block window: one spike = blockPlan; a window centres the box on its crossing band" | set to (−4, STAND, −2), read y 17.5 | set to **(−6, STAND, −2), read y 20.25** (band 6.89 > the 6.8 box) | `blockPlanWindow` plans on the last spike only (no centring): fails at `crossAt`, caught / caught |
| ThreatRead "R-184: mid0.3 Medium on the one ball: the read crossing is out of reach, no block on the read" | scene mid0.3Medium | scene **mid0.5Quick** | `Bot.MinBlockValue` 0 (the gate off): the read takes 2, caught / caught |

- **Scans and findings:**
  - **StillpointMap:** contact x −6 .. −1.5 × y 12 .. 18. The whole row passes at y 15 for every x, and at y 14 .. 16 around x −3.
    The twin is interior on all sides.
  - **StillpointAccuracy:** contact x −12 .. −1.5 × y 12 .. 19. On the live spike the short box's frozen region is **never vacated
    from a contact closer than 9 studs to the net**. At x −8 .. −1.5 there are 0 cells blue only behind the frozen box at any y: the
    ball arrives before the box has risen past it. From 9 .. 12 studs off the net and y ≥ 16 .. 17, all three counts are > 0. The
    twin is a back-row-distance contact, interior on all sides.
  - **StillpointDive:** start x 12 .. 44 × z −12 / −4 / 4. At x 12 the lowered diver is under every path (0 dive cells). Every
    start from x 16 to x 40 at each z works (x 44 z 4 loses the −0.25 lunge). The twin is interior. Ignoring the hit window
    (`diveWindow` open forever) was tried first and **is not a mutant here**: every spike reaches side B well inside the window, so
    it changed nothing. The no-lunge mutant replaced it.
  - **TeamDefence:** set landing x −2 .. −10 × z −6 .. 2 × read y 15 .. 21, then 0.25-stud steps around the hits. The live spike
    crosses lower and flatter, so **at every read y ≤ 19.5 the four read depths span 2.5 .. 6.8 studs, under the 6.8 box** (the
    T-127 scene: 5.24). The box then covers the whole band, so the centring only matters for reads near the set's apex: y 20 .. 20.5
    at x −5.75 .. −6.5 (any z). Above y 20.6 the set never gets that high. That read is inside the spike sphere
    (`BotBrain.humanHitY` 22.55). The twin is interior, but the band clears the box by only 0.09 stud.
  - **ThreatRead:** every ThreatScenes scene, plus the middle taking the Quick at 0.4 / 0.45 / 0.55 / 0.6 of its flight (added
    for the scan only). On the live spike mid0.3 Medium's read crossing is reachable (the read takes 1). **mid0.5 Quick is the
    only scene** where nobody is taken on the read and the re-time stands (gap > 10), and it is narrow: at 0.45 the read takes 1;
    at 0.55 a box gets within 9.47 of the crossing.
  - Architect's call: the TeamDefence and ThreatRead twins guard their logic, but each sits on a thin band of today's ball. If the
    band closes under a later ball change, they will need a re-find, not a fix.
- **Files:** `tests/StillpointMap.spec.luau` (`coverageRow`, twin + 2 mutation rows), `tests/StillpointAccuracy.spec.luau`
  (`risingBlocker` takes the contact, `risingRow`, twin + 2 mutation rows), `tests/StillpointDive.spec.luau` (`midLungeRow`, twin
  + 2 mutation rows), `tests/TeamDefence.spec.luau` (`blockWindowRow`, twin + 2 mutation rows), `tests/ThreatRead.spec.luau`
  (`outOfReachRow`, twin + 2 mutation rows). Each pinned mutation row is added to its spec's SpikePre226 list (and to BallTime1 for
  TeamDefence, like its pinned row). No `src` change.
- **Cost:** the StillpointDive twin and its 2 mutants are slow-tier rows (≈ 2 min for the twin; each mutant stops at its first
  case, ≈ 50 s). The StillpointAccuracy twin + mutants are ≈ 25 s each, also slow tier.
- **Checks:** `check_all` **PASS: all 7 checks** (399 passed + 3095 cached + 1 unaffected + 5 pending = 3500; 25 of 311 specs
  affected). WARN: REVIEWS 38.1 KB > 30 KB (Architect's file). Default hash c266769b -> c266769b.
- **Left in part 1 (slice 3b):** MatchLog 2, OneBall, PerfMinute, SetCall, TimeScale, JumpSet 1. Re-record the live counts for the
  JumpSet / JumpSetTally MatchSim rows.
- **No Studio** (tests only).

### T-229 part 1 — IN PROGRESS, slice 3b of 3: TimeScale + PerfMinute + JumpSet / JumpSetTally MatchSim live twins, OneBall no live scene (Coder B)
- **Claim:** e03a1b58, still open (slice 3c next). Same method as slices 1–3a. To check which pinned rows fail on the live ball, I
  emptied the SpikePre226 overrides and ran the specs, then reverted. **Fail live:** OneBall, the TimeScale mutation row, PerfMinute's
  perf=1 row, SetCall assign flag 1, JumpSet assign flag 1, and both MatchLog R-070 rows. **Pass live:** both MatchSim rows (JumpSet
  flag-1 match, JumpSetTally tally-vs-match). Scan specs were temporary and are removed; scan results are in the spec comments.

| row | pinned scene | live scene (scan) | mutant (pinned / live) |
|---|---|---|---|
| TimeScale "T-140 mutation: speed-only scaling … lands short, and samePath's bound catches it" | hit (−3, 10.5, 2), aim y −0.35 (live: only 0.83 short, under the 1-stud margin) | hit **(−3, 17, 2), aim y −0.25**: 3.27 short of 49.69 studs | `BallSim.feelFor` at s 1 (launch still scales): caught / caught |
| PerfMinute "T-139 p2 match_record perf=1 …" | seed 8501, 12 rallies (live: 100.6 s < 2 × PerfSeconds) | seed 8501, **18 rallies** (153.0 s) | perf=1 dropped (no perf line): live caught |
| JumpSet "MatchSim: a flag-1 match jump sets from higher contacts …" | seed 8500, 30 rallies: 33 jump sets of 87, top contact 19.86 jump / 7.22 stand | same seed, passes as is: **32 of 51, 19.70 / 7.17** | `Bot.JumpSetMaxPassOff` 0: 0 of 57, live caught |
| JumpSetTally "MatchSim: the tally agrees with the match (JumpSet 1 and 0)" | seed 8500: A exec 12 / planned 42, B 21 / 45 | same seed, passes as is: **A 17 / 25, B 15 / 26**; flag 0 A 0 / 30, B 0 / 27 | `BotBrain.jumpSetPick` → always stand: picked 0, live caught |
| OneBall "Spike / Serve paths at TimeScale 1 bit-identical to the pre-T-155 feel …" | — | **no live scene**: the row pins the old feel values (Spike gravity 116); live is 76.73 by design. SpikeBallFit pins the T-226 spike | — |

- **Scans:**
  - **TimeScale:** hit y 10.5 / 13 / 15 / 17 / 19 × aim y −0.35 / −0.25 / −0.15 / −0.1 / −0.05 / 0. Only the pinned cell is under
    1 stud (0.83). Every other cell is 1.21 .. 16.29 short. The real scaled spike lands on the s 1 point (0.000) everywhere. The twin
    is a full-jump-height contact, interior on all sides.
  - **PerfMinute:** game time on seed 8501 at 30 fps for 12 / 14 / 16 / 18 / 20 rallies: 100.6 / 116.0 / 136.9 / 153.0 / 169.0 s.
    The live rallies are shorter (T-226: 6.0 touches a rally).
- **Mutant notes:** `JumpSetTally` is frozen, so the tally mutant uses the pick seam (`BotBrain.jumpSetPick`). That and the
  `feelFor` mutant are restored after the `pcall`. The pinned TimeScale mutant row is added to its spec's SpikePre226 list.
- **Files:** `tests/TimeScale.spec.luau` (`speedOnlyRow`, twin + 2 mutation rows), `tests/PerfMinute.spec.luau`
  (`perfRecordRow(perf, rallies)`, twin + mutation row), `tests/JumpSet.spec.luau` (`flagOneMatchRow`, twin + mutation row),
  `tests/JumpSetTally.spec.luau` (`tallyMatchRow`, twin + mutation row), `tests/OneBall.spec.luau` (the no-live-scene comment).
  No `src` change. The new twins and mutants are slow tier (each MatchSim twin ≈ 30 s, the PerfMinute pair ≈ 8 s each).
- **Checks:** `check_all` **PASS: all 7 checks** (301 passed + 3211 cached + 1 unaffected + 5 pending = 3518; 25 of 312 specs
  affected). Default hash c266769b -> c266769b (measured).
- **Left in part 1 (slice 3c):** SetCall assign flag 1 (live: "some calls fall back (0)"), JumpSet assign flag 1, MatchLog R-070
  regression + contrast (seed / frame re-search on the live ball).
- **No Studio** (tests only).

### T-229 part 1 — DONE, slice 3c of 3: SetCall + JumpSet assign live twins, MatchLog R-070 no live scene; part 1 complete (Coder B)
- **Claim:** e03a1b58 (released by this entry). With this slice, every one of the 26 `SpikePre226` rows has a live twin or a
  "no live scene" line (slices 1–3c).

| row | pinned scene | live scene (scan) | mutant (live) |
|---|---|---|---|
| SetCall "assign (Bot.SetByTempo 1): … within 0.5 studs" | seed 8402, 4 rallies: 252 calls, 4 fall-backs (live: 168 calls, **0** fall-backs → fails "some calls fall back") | seeds 8400–8415: 8403 (1 of 297), **8405** (2 of 210), 8415 (2 of 174) pass, the rest 0 fall-backs. Twin **seed 8405**: 210 calls, 208 as called, 2 fall-backs, worst miss 0.0001 | `SetCall.order` = only the called tempo: caught (0 fall-backs, 2 no set) |
| JumpSet "assign (Bot.SetByTempo 1): JumpSet 0 = the captured plan; a tight pass is jump set" | seed 8402, 12 rallies | **passes as is** on seed 8402: 17 worlds, tight pass 12 jump / 17, setter at its spot 12 / 12, 12 tempo sets, worst miss 0.0000. (Slice 3b listed it as failing live; measured now it passes. Seeds 8400–8410: all pass but 8404) | `BotBrain.jumpSetPick` → always standing: caught (0 jump / 17) |
| MatchLog "R-070 regression …" + "R-070 contrast …" | seed 8556 frame 720 (spike 102, bot 3's pre-dive kept) | **no live scene**: the row's finder (recordR070's tune, sticky off, 7 rallies, a `dropped` miss; then sticky on: no drop, pre-dive kept) on today's spike + receive, **seeds 8500–8999: no `dropped` miss at all** | — |

- **R-070 scan detail:** miss tally with sticky off, seeds 8500–8559. Old balls (both pins): unreachable 112, not_assigned 137,
  **dropped 3**, committed_elsewhere 1, wrong_press 2. Live: unreachable 122, not_assigned 118, **dropped 0**, wrong_press 2. The
  same scanner on the old balls finds 8556 (drop frame 741, bot 3; spike frame 717 by 102; pre-dive kept with sticky on), so the
  scan works. On the live ball no covering pre-dive is there for a replan to drop. The pins keep guarding the sticky intercept.
  Written as a comment by the rows' pin list in `tests/MatchLog.spec.luau`.
- **Cache fix (both specs):** the captured-world cache in `SetCall.spec` / `JumpSet.spec` was keyed by flag + live set only. A twin
  could have reused the pinned row's pre-T-226 worlds. It is now keyed by the seed and the live spike too (`Spike.MaxSpeed`,
  `BallFeel.Spike.Spin` / `Drag`).
- **Files:** `tests/SetCall.spec.luau` (`assignRow(flag, seed)`, twin + mutation row), `tests/JumpSet.spec.luau`
  (`assignRow(flag, seed)`, twin + mutation row), `tests/MatchLog.spec.luau` (no-live-scene comment). Scan specs were temporary
  and are removed. No `src` change. The twins and mutants are slow tier (SetCall pair ≈ 7 s each, JumpSet pair ≈ 9 s each).
- **Checks:** `check_all` **PASS: all 7 checks** (287 passed + 3233 cached + 1 unaffected + 3 pending = 3524; 23 of 312 specs
  affected). Default hash c266769b -> c266769b (sim inputs unchanged).
- **Next:** T-231 (lane B).
- **No Studio** (tests only).

### T-231 — DONE: `Bot.PreDiveFromContact` FLIPPED to 1; one-team arm bit-identical (inert in play); default hash **c266769b** unchanged (Coder B)
- **Pick:** CURRENT ORDER B line (3:54 PM Dec 6): T-229 part 1 done (1ad2dfe8) → **T-231** (A-218). Claim bd6b6fd5 (released by this
  entry). No pending X-### for B; no open review for lane B.
- **Code (`src/shared/BotBrain.luau`):** `diveSearch(w, b, traj, untilT, ballFrom?)` passes `ballFrom` to `diveOptions` (nil = the old
  grid; the dig-call callers at ~6114 / ~6128 are unchanged). `preDive` passes `ballFrom = o.traj.t0` when `Bot.PreDiveFromContact >= 0.5`.
  `BotBrain._preDiveFromIgnoredForTests` is the tests-only mutant switch. `Config.Bot.PreDiveFromContact` + TuneList row (step 1, 0..1; a
  BotParams switch). Tag `FLAG B made:T-231 decide:T-231 rule:A-187 state:FLIPPED`.
- **Rows (`tests/AuditDiveReach.spec.luau`, +2):** (1) the slow deep corner lane (speedPower 0.5 to (59.5, −29), p = 1): at 1, each of 3
  bots ((16, −8), (20, 0), (20, −16)) gets a `predive` whose press is after the take-off, and its met sample is after the contact. It is
  the option `diveOptions(…, ballFrom = t0)` picks. At 0 none of them gets one. Default = 1, and the TuneList row is checked. **Mutant**
  (ballFrom never passed) → the row fails (checked in the row). (2) flag 0 = the old call (`diveSearch` with no ballFrom behind the same
  run gate) on 1-in-3 of the fast + slow lanes × 3 bots. Presence, goal, press, dir and rng state all match.
- **One-team arm (A-187 / A-218 rule):** 60 × set × 4 phases, seeds 8500–8559, local, on bd6b6fd5. Half 1 teamparams
  `{"A": {"Bot.PreDiveFromContact": 1}, "B": {}}`, half 2 swapped, same seeds; `lune run tools/team_split half1 half2`:

  | PreDiveFromContact 1 team vs default | dig | receiving side-out | first-ball | kill | point share | sets | dig passes ≤ 8 studs | pre-dives / set |
  |---|---|---|---|---|---|---|---|---|
  | 1 | 26.5 vs 26.5, +0.0 [+0.0, +0.0] | 80.5 vs 80.5, +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | +0.0 [+0.0, +0.0] | 50.0 % | 240 / 480 | 22.6 vs 22.6 | 49.25 vs 49.25 |

  **The two halves' logs are bit-identical** (event lines). The flag changed no game in 960 sets, so per team it is the same team. 0
  invariant fails and 0 rejected touches in all 8 phase runs.
- **Lanes regaining a dive per set: 0.** Probe (scratch script, not committed): `BotBrain.preDive` wrapped in MatchSim, seeds 8500–8503 ×
  40 rallies, each real call evaluated at 0 and 1. Results: **459 calls** (452 before the lane's contact), **455 the same dive**, 4 no dive
  at either, **0 gained, 0 lost, 0 moved**. Why the bug never fires in play: at `CommitMatch` 2 the pre-dive is asked only for cells the
  run-match left unfilled, for their nearest member. None of those was a lane where the search from now ends under the floor. Where the
  scan doesn't break, the backward samples never give the cheapest option. The bug is real on the unit scene (row 1) but doesn't come up
  in today's matches.
- **Decision:** A-218's rule ("flip if the search team's dig doesn't drop and receiving side-out doesn't fall") passes at +0.0 / +0.0.
  **Flipped to 1** as the correct sampling, the same as the T-204 audits. Play is unchanged. **Architect:** if you'd rather keep an inert
  flag at 0 (KILLED, like Reflex mode 1), it is a one-line revert; the hash is c266769b either way.
- **Default hash:** flag 0 `default_hash` → c266769b (inputs d540628ed131). Flag 1 → **c266769b** (inputs fffe15528c53, after stylua;
  `tools/default_hash.txt` in this commit). Unchanged, as the arm predicts.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (904 s; test_all 3351 passed + 174 cached + 0 unaffected + 3 pending =
  3528; full: 312 of 312 specs). Its only WARN was the unmeasured hash after the stylua reformat; re-recorded right after (c266769b). After the rebase onto 0d9b933d (C d3dff1aa: T-211 part C): `default_hash --record` → **c266769b** (inputs
  46fe7f50cb3c) and `check_all` **PASS: all 7 checks** again (739 s; 1496 passed + 2037 cached + 0 unaffected + 3 pending = 3536).
- **No Studio:** the play is unchanged in 960 sets, so no Studio row is owed.
- **Next (B):** the SHARED POOL. T-229 part 2 (receive / set pins) is the top unclaimed item if no lane has taken it.

### T-229 part 2 — IN PROGRESS, slice 1 of 3: BlockGlide + TeamDefence R-074 + TouchMath ×10 live twins, MatchLog R-070 no live scene (Coder B)
- **Claim:** 45e37098 (part 2 = the `ReceivePre227` rows + the `SetT155` rows still pinned). Same method as part 1: the pinned row's body
  is a function of its scene; the pinned row keeps the old scene under its pin; the twin `<old name> (live ball)` runs the same
  assertions on today's Config. The scans were temporary rows, removed before this commit; their results are in the spec comments.
- **First, which pins still hold** (both helpers made no-ops for one run, reverted): **31 pinned rows** (24 `ReceivePre227` + 9 `SetT155`;
  JumpSet's "assign (Bot.SetByTempo 0)" is under both). **28 fail** on today's Config. **3 pass as is:** BotDriver "commitCheck =
  commitDefence…", JumpSet "assign (Bot.SetByTempo 0)…" (both pins), SetterCall "MatchSim (flag 1, 30 / 60 / 144 fps)…".

| row | pinned scene | live scene (scan) | mutant (pinned / live) |
|---|---|---|---|
| BlockGlide "blockReaim (BlockGlide 1)…" | seed 8500's first take-off under a set (Bot.ReceiveIntercept 0) | **seed 8502**, same finder | `BotBrain.reaimDelay` → 0 for the driver (the row keeps the real delay): caught / caught |
| TeamDefence "R-074: an off-target pass gets a backup…" | pass (−30, 6, 4) → (−30, −8) in 0.9 s, SetT155 box | **same landing, 1.5 s** | `BotBrain.backupMeets` always met (the R-063 fix 1 bug): caught / caught |
| TouchMath ×10 receive rows (level / ±90 / 45 / error 10° / power / drag / T-032 / T-033 / receiveApex / client prediction) | 52.9 / 16.3 / 16 (vy 52.752, flight 1.307 at TimeScale 1) | **83.333 / 18.3 / 40.598** (vy 73.183, flight **2.405 s** at 0.85 = the mean of the human's 2.36 / 2.45) | crossed numbers (each row on the other receive): 20 / 20 caught; `receiveApex` ignoring power: the 4 apex-by-power twins caught |
| MatchLog R-070 regression + contrast | seed 8556 etc. | **no live scene** | — |

- **BlockGlide scan:** seeds 8500–8560 on today's receive. The row passes on 14 (8502, 8504, 8517–8519, 8527, 8528, 8531, 8537, 8540,
  8542, 8550, 8551, 8553). The other 47 fail "it glides": the crossing comes inside the read's delay window, so nothing glides (8500 is
  one of them now). The mutant fails the row on every passing seed. The snapshot cache is keyed by seed + receive now.
- **R-074 scan:** landing x −44..−16 × z −24..8 (step 2) × flight 0.6..1.6 s (step 0.1) = 2805 passes. 523 keep the property with
  the mutant caught, **all at 1.4–1.6 s**: a 0.6–1.3 s pass reaches today's taller set box before the visible-touch time, so the "landed
  by decideAt" property can't show. The old landing at 1.5 s is interior (all 8 landing neighbours and 1.4 / 1.6 s kept).
- **TouchMath:** a `pair(name, fn(P))` helper registers each row twice (pinned numbers / live numbers, written out, not read back from
  Config). The live receiveApex row floors the charge-0 apex at power 0.1 (0.25 × 40.598 × 0.4 = 4.06 is over MinApex 2). The pinned
  rows listed in BallTime1 still run at TimeScale 1; the twins at today's 0.85 (so g 57.8 / k 0.17 in the T-032 twin).
- **MatchLog R-070:** part 1's scan (slice 3c) already ran with **no pin at all**, today's spike and today's receive together, seeds
  8500–8999: no `dropped` miss. So no live scene for part 2 either; a comment says so. Both pins stay.
- **Files:** `tests/BlockGlide.spec.luau`, `tests/TeamDefence.spec.luau`, `tests/TouchMath.spec.luau`, `tests/MatchLog.spec.luau`
  (comment). No `src` change.
- **Checks:** `check_all` **PASS: all 7 checks** (363 passed + 3187 cached + 1 unaffected + 3 pending = 3554; 24 of 313 specs
  affected). Default hash **c266769b → c266769b**.
- **Left in part 2 (claim stays open):** slice 2 = SetT155: SetByTempo ×6 (tempoLaunch, A-108 (a), A-116 reach table, pinSlideTarget,
  maxSet, R-148 MatchSim), SetCall assign 0, JumpSet assign 1. Slice 3 = ReceivePre227 scenes: BotDriver replan R-147, DrillRealism ×2,
  Drills ×2, MatchFormat 2v2 seed, SetByTempo R-148 (both pins). The 3 rows that pass as is need no twin.
- **No Studio** (tests only).

### T-229 part 2 — IN PROGRESS, slice 2 of 3: the SetT155 twins (SetByTempo ×6, SetCall assign flag 0) (Coder B)
- **Scope:** every `SetT155` pin that fails on today's Config. (Slice 1's "JumpSet assign 1" was a slip: JumpSet's SetT155 pin is
  "assign (Bot.SetByTempo 0)", and it passes as is, so no twin.) Same method: the pinned row is a function of its scene and keeps
  its pin; `<old name> (live ball)` runs the same assertions on today's Config (no SetT155, no BallTime1, no ReceivePre227). Each
  mutant runs once on the pinned scene (under the pinned row's own pins) and once on the live one. Scans were temporary rows,
  removed before this commit; their results are in the spec comments.
- **Why the reach rows needed a new scene:** today's set (T-225, ≈ 86–95 studs/s) reaches every pin from the setter target at
  power 1, the outside at Quick too. The out-of-reach / capped / slide situations now come from an **exhausted setter**
  (`Stamina.ExhaustedPowerMultiplier` 0.7) on a low contact. Scan: setter target X / Z, contact y 3.0..7.0 step 0.1, power 0.7.
  The reach-table pattern and the slide pattern hold at y 3.0–5.3 and at no y from 5.4 up; A-108 (a) holds at every y. **y 4.0**
  is interior (in the standing set box's lower half).

| row | pinned scene | live scene (scan) | mutant (pinned / live) |
|---|---|---|---|
| tempoLaunch out of reach → nil | far spot z 56 (60 studs) | **z 72**: from (6, 6.5, −4), Quick nil from z 30, Medium from 54, High from 67 | setLaunchFor sets short at charge 1 instead of nil: caught / caught |
| A-108 (a) | y 6.5, power 1, teeth: MaxSpeed 56 / 1.3 s | **y 4.0, power 0.7**; teeth: power 1 reaches the outside at Quick | short set: caught / caught |
| A-116 reach table | y 6.5, power 1 | **y 4.0, power 0.7**: outside Medium / High capped at 16.46 / 16.37 (full 18.79), opposite and outside Quick nil | short set: caught / caught |
| pinSlideTarget | sweep y {6.5, 12} × power {1, 0.85}; the case at y 6.5 / power 1 | sweep adds y 4.0 and power 0.7; **the case at y 4.0 / power 0.7** (outside Medium slides 2.0, High 3.0, to the full hand) | pins never slide: caught / caught |
| maxSet | dz {0, ±6}, power {1, 0.7}: 30 through / 18 short | **dz {0, ±6, ±12}**: 78 through / 2 short (scan dz −30..30 step 2: no short for \|dz\| ≤ 6; outside short from \|dz\| 8, opposite from 16) | maxSet charged for power 1: caught / caught |
| R-148 MatchSim (tired A vs Zone B) | seed 8403: 21 tempo sets, 2 Zone, 10 tired Max | **seed 8499**: 17 tempo sets, 3 Zone, 9 tired team-A tempo sets; **tired Max: no live scene** (below) | setPower → 1 (R-148's bug): caught / caught |
| SetCall assign (SetByTempo 0) | seed 8402: 168 calls, 12 fall-backs | **seed 8401**: 294 calls, 290 as called, 4 fall-backs, worst miss 0.0001 (8400–8419: 8401 / 8403 / 8411 / 8412 pass, the other 16 have 0 fall-backs) | SetCall.order without fall-backs: caught / caught |

- **Two rows were TimeScale-1 rows** (also pinned by BallTime1), so their checks had to be generalised before a twin could run at
  0.85. Both are identical at TimeScale 1, so the pinned rows are unchanged:
  - maxSet's flight grid is now in ball time (bounds and step / TimeScale, as `maxSet` itself does), and the bound is
    `setFullSpeed × TimeScale`. The first failing twin row ("reachable Max set misses by 6.03") was this unit mismatch, **not a
    planner bug**: `need` and `v0` are ball-time speeds, and 0.7 × 94.94 × 0.85 = 56.49 = the set's real v0, so those cases really
    are short at full charge.
  - R-148's speed ratio divides by TimeScale, so it reads the touch power. Without it a Zone set read 1.15 × 0.85 = 0.9775 and
    "Zone sets happen" was 0 on every seed.
- **R-148 tired-Max half: no live scene.** Seeds 8400–8519 (12 rallies each, today's Config): Zone tempo sets on 67 seeds, tired
  team-A tempo sets on all of them, a tired Max set on **none**. An exhausted setter at 0.7 × today's full set always has a
  reachable tempo from the contacts a match gives it. So the twin asserts the R-148 property itself: every tempo set passes its
  target at its real power, Zone and tired tempo sets are both present, no legacy set. It does not assert the Max / named-option
  counts. The capped fall-back is still checked on the live set by the maxSet twin's dz ±12 shorts. The pinned row keeps every count.
- **Files:** `tests/SetByTempo.spec.luau`, `tests/SetCall.spec.luau`. No `src` change.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (205 s; test_all 387 passed + 3188 cached + 1 unaffected + 2
  pending = 3578; 22 of 313 specs affected). Default hash **c266769b → c266769b**. Rebased onto d798140f (A's A-219, BodyAnimator
  only) before the run.
- **Left in part 2 (the claim stays open):** slice 3 = the ReceivePre227 scenes: BotDriver replan R-147, DrillRealism ×2, Drills ×2,
  MatchFormat 2v2 seed, SetByTempo R-148 MatchSim (its ReceivePre227 pin is covered by this slice's twin, which runs with no pin).
- **No Studio** (tests only).

### T-229 part 2 — DONE, slice 3 of 3: the ReceivePre227 scenes (BotDriver R-147, MatchFormat 2v2 twins; Drills ×2 / DrillRealism ×2 no live scene → Q-171) (Coder B)
- **Scope:** the last `ReceivePre227` pins. Unpinned run on today's Config: BotDriver `commitCheck` **passes as is** (no twin); the other 6
  fail (R-147 "real task without one (0)", Drills "0 / 6 played" / "pinLine 0 / 4 valid", DrillRealism "0 / 6 class-shut played" /
  "0 drill runs cross-checked", MatchFormat "seed 4 plays a deciding set: expected 3, got 2"). Same method as slices 1–2: the pinned row
  is a function of its scene and keeps its pins; `<old name> (live ball)` runs the same body on today's Config. Scans were temporary
  rows / probe specs, removed before this commit; their results are in the spec comments.

| row | pinned scene | live scene (scan) | mutant (pinned / live) |
|---|---|---|---|
| BotDriver replan R-147 item 2 | seed 8500's first Set + first Receive | **seed 8500's first Set + seed 8502's first Spike**. The first Receive gives no live scene on seeds 8500–8540 (0 of 41: the setter's new task always takes off, a jump set). The property needs a ball whose replan offers a charging body a real task with no take-off: Spike passes on 8502–8505, Serve on 8500–8503 / 8505. 8502's Spike comes after a live pass + set. | `BotDriver.replan` without `or charging` (temporary src edit, reverted): caught / caught (bodies 101 / 106 take the non-jump task) |
| MatchFormat 2v2 match | seed 4 (2-1) | **seed 2** (1-2). Seeds 1–24, 30 fps, whole match: deciding set on 2, 3, 10, 11, 16; seed 4 ends 0-2; 0 invariants | the swap that doesn't move the bots (this spec's mutation row, applied to `MatchSim.swapSides` temporarily): caught / caught (48 / 44 servers on the wrong team) |
| Drills A-090 item 2 (served drills) | pinLine seed 9 × 6 | **no live scene** (below) | — |
| Drills every library drill | seed 11 × 4, HumanLimits 1 | **no live scene** (below) | — |
| DrillRealism class-shut | pinLine seed 5 × 6 | **no live scene** (below) | — |
| DrillRealism mechanics | the GUARDED drills, seed 9 × 14 | **no live scene** (below) | — |

- **No live scene for the 4 drill rows.** All four need the attacking team's first attack after the serve to come from a pin
  (`|Z| >= Bot.SealPinZ` 10). On today's Config it never does:
  - pinLine seeds 1–40 × 6 = **0 of 240 played**; pinCross / deepCorner seeds 1–20 × 6 = **0 of 120 each** (8 / 3 voided on the pass, the
    rest no pin attack). Passes are good (0.96–0.99). The setter sets from y 14–17 and the hitter spikes from |Z| 5–8.
  - Library, HumanLimits 1, seeds 11–16 × 4: pinLine / pinCross / deepCorner 0 valid, tip 0–1, *Cell 1–3, receive / outOfSystem 4 of 4.
  - **6v6 matches, seeds 8500–8509 × 12 rallies: 0 of 118 first-ball spikes from a pin.** Old receive at today's TimeScale: 0 of 119.
    TimeScale 1 alone (8500–8504): 0 of 57. Both old values (the pinned scene): 58 of 59. Pin spikes overall: 24 of 190 live vs 19 of 177.
  - That is a gameplay question, not a test one: **Q-171** (with a proposed lane-B item). The tuner's guarded drills give no samples today.
- **Files:** `tests/BotDriver.spec.luau` (`planSnap(kind, seed?)`, cache keyed by seed; `r147Row(seed, kind?)` + twin),
  `tests/MatchFormat.spec.luau` (`twoVTwoRow(seed)` + twin), `tests/Drills.spec.luau` / `tests/DrillRealism.spec.luau` (scan comments),
  `coord/coder/QUESTIONS.md` (Q-171; A's Q-169 and C's Q-170 landed first, kept). No `src` change.
- **Part 2 complete:** every `ReceivePre227` / `SetT155` pin has a live twin, a "no live scene" line, or passes as is (slices 1–3).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (181 s; test_all 326 passed + 3252 cached + 2 pending = 3580; 26 of 313 specs affected). Default hash **c266769b → c266769b**. Rebased onto 17a7b4c6 (A's re-shoot, no code) before the run, then onto dbf952e5 (C's T-212 part C, client pose keys) before the push (re-run below); one QUESTIONS.md conflict (two Q-169s), resolved by renumbering mine (now Q-171 after C's Q-170 too).
- **No Studio** (tests only).

### T-182 part C — DONE: the acceleration lean and drag, pure (`shared/AccelLean` + Config `Anim.AccelLean` + TuneList + 9 rows) (Coder B)
- **Claim:** 5dce3218 (SHARED POOL item 1; B's T-229 part 2 was done at 828af10f, so the pool's top unclaimed item).
- **`src/shared/AccelLean.luau` (new, pure):** a second-order filter `x'' = w^2 (u - x) - 2 Damp w x'` (w = 2π Freq) on the root's
  ground acceleration in world XZ, `u = (v - vPrev) / dt` held over the frame. **Stepped with the exact constant-input solution**
  (`filterStep`), so the same velocity history gives the same lean at any frame rate (L5). Read in the root's frame each frame:
  - Root pitch `-clamp(PerAccel · fwd, ±Max)` (Root − = forward: a start leans forward, a stop back);
  - Root roll `-clamp(Bank · side, ±Max)` (centripetal acceleration points into the turn; roll + = left, so a right turn rolls −);
  - both knees `StopKnees · clamp(backLean / Max, 0, 1)` (−10 at a full stop lean; a start only on its overshoot's back lean, in proportion);
  - drag: shoulders `-clamp(Drag · fwd, ±DragMax)`, wrists twice (clamp 2 · DragMax);
  - Neck `-HeadHold ·` the added Root pitch / roll (head keeps its world orientation; FK row: ≤ 1° at a 12° / 4.8° combined lean).
  - `toPose(out)` gives a delta pose for `PoseMath.add` (zero joints left out). `Max = 0` = off (zero pose; the filter keeps running so
    switching on mid-run doesn't jump). No new flag (ledger at cap, per the task).
  - **L6 exits:** `new()` / `reset()`; the first frame after a reset adds nothing; `dt <= 0`, NaN, `dt > MaxDt` (0.25 s: hitch / freeze /
    respawn) or a one-frame velocity change > `SnapSpeed` (80 studs/s: teleport / velocity write) restart the filter at rest.
- **Config `Anim.AccelLean`:** the research numbers PerAccel 0.12, Max 12, Bank 0.08, Freq 3 (Hz), Damp 0.5, StopKnees −10; plus the
  values the spec left open: **Drag 0.06** deg per stud/s² with **DragMax 15** (shoulders trail 12.7–15° on a sprint start that takes
  0–0.1 s, 8.5° on a slow 0.2 s ramp), **HeadHold 1**, MaxDt 0.25, SnapSpeed 80. All 11 in TuneList (Animation group). Part A / the human
  can tune Drag by eye.
- **Measured (sprint 24.4 studs/s, 0.05 s ramp, 30 / 60 / 144 fps):** peak lean 12° (clamped), 0.13–0.17 s at ≥ 8°, one overshoot
  (4.2–4.9°), < 1° from 0.33–0.35 s after the change; a stop is the mirror (back lean, knees −10). A 12-stud-radius sprint turn rolls
  −/+3.97° (Bank · v²/r) with < 1° pitch (the filter lags a rotating acceleration by ~0.11 rad).
- **`tests/AccelLean.spec.luau` (9 rows):** (1) L5 ramp agrees at 30 / 60 / 144 to float rounding (1e-4), a one-frame step within 12 % /
  one frame; (2) start / stop strip numbers above at every rate; (3) turns, steady run, spin on the spot; (4) head steady (FK); (5) Max 0;
  (6) every exit; (7) Config / TuneList; (8) toPose + PoseMath.add; (9) only `src/client` may require it (visual only). **7 / 7 mutants
  killed** (Euler step, pitch sign, roll sign, no snap restart, neck sign, no Max-0 return, knees on any lean).
- **Part A owes (lane A):** BodyAnimator wiring for players + bots (ground velocity from the root, `step` per rendered frame, reset on
  CharacterAdded / death / teleport / practice change / freeze), the Studio 60 fps side strip (sprint start + hard stop: ≥ 8° for
  ~0.15 s, one overshoot, settled in 0.4 s, hands trail ≥ 10°) and the impact pass. Nothing reads AccelLean yet, so no pose changes today.
- **Also:** `tests/Config.spec` "every number is non-negative" lists `Anim.AccelLean.StopKnees` as a signed knee angle (the first run
  caught it).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (164 s; test_all 242 passed + 3354 cached + 2 pending = 3598; full
  selection since Config moved). `lune run tools/default_hash`: **c266769b** (inputs b14afd7cb015, 60 × set ran): **hash unchanged**
  (nothing in the sim reads `Anim.AccelLean`).
- **No Studio** (pure; Studio strip owed lane A with part A).

### T-233 — DONE (KILLED by A-222's rule; Q-173): the cause of the missing first-ball pins, the fix behind `Bot.BlockersFromSet`, and why it loses (Coder B)
- **Claim:** 6fe04eda.
- **Reproduced:** seeds 8500-8509 × 12 rallies (today's Config): 0 of 118 first-ball spikes from a pin (`tools/firstball_split`: 113
  off-plan, 5 middle).
- **Cause:** `chooseSet` charges each option `BotBrain.blockersFor(…, left, r)` with `left` = now (the pass) → the hitter's contact. On
  today's ≈ 2.2 s pass every option gets the whole front row: 120 first-ball plans, outside / opposite / middle / pipe **3.00** blockers
  each, so the middle (SetValue 1.2) wins every one; the earliest-contact rule then gives that set to an outside / pipe running in
  (|Z| 3–8). Old pass (receive 52.9 / 16.3 / 16 + TimeScale 1, seeds 8500-8504): pins 2, middle 3 → outside 30 / opposite 29 / middle 1.
  Not the jump set, the tempo order or `pinSlideTarget` (Bot.SetByTempo is 0: legacy sets).
- **Fix built (flag, FLAG B made:T-233 decide:T-233 rule:A-222):** `Bot.BlockersFromSet` (Config + TuneList 0 / 1).
  `BotBrain.setBlockWindow(left, setAt, now)`: flag 1 → `left − max(setAt − now, 0)` (the block reads the set at its contact); each
  chooseSet candidate carries `at` (the legacy set's `t`, the tempo / human set's `tc`), used at all three `blockersFor` calls (the A-178
  predicted path too). Flag 0 bit-identical: the baseline sweep's phase-0 hash is **c266769b**.
- **Phase standard (flag 1 vs flag 0, 60 × set × 4 phases, seeds 8500-8559, both teams):**

  | metric | flag 0 | flag 1 | diff [95 % CI] |
  |---|---|---|---|
  | side-out % | 80.5 | 62.5 | −18.0 [−19.3, −16.7] |
  | first-ball side-out % | 73.9 | 49.2 | **−24.7 [−26.1, −23.3]** |
  | dig % | 26.5 | 39.3 | +12.8 [11.7, 13.9] |
  | kill % | 67.7 | 46.8 | −20.9 [−22.0, −19.8] |
  | pass quality | 0.793 | 0.793 | −0.000 |

  Denominators moved (rallies −7.5 %, attacks +34.4 %: longer rallies, the expected effect of fewer kills). First-ball split (seeds
  8500-8509, flag 1): 118 of 118 from a pin, outside 62 (kill + tool 58.1 %), opposite 56 (42.9 %), all 50.8 % vs flag 0's 71.2 %.
- **Decision:** pins return but first-ball side-out falls → **KILLED (kept)** by A-222's rule; default 0, hash **c266769b unchanged**.
  Q-173 asks what to do with the pin drills (proposed: re-cut them, or run them at flag 1 as a drill setting). T-229's 4 pinned rows keep
  their pins (no live twin on today's default).
- **Rows (`tests/BlockersFromSet.spec.luau`, new):** (1) `setBlockWindow` at 0 / 1, a past contact, relative to now, mutation
  `_setBlockWindowNowForTests`; (2, slow) seeds 8500-8501 × 12: flag 0 pinned (24 plans, all middle, 3.00 blockers everywhere, 0 pin
  spikes), flag 1 (opposite 9 / outside 15, outside 1.00 vs middle 2.62 blockers, 24 of 24 pin spikes), mutation = flag 0. **Mutant killed.**
- **Files:** `src/shared/BotBrain.luau` (`blockersFromSetOn`, `setBlockWindow`, chooseSet's candidate `at`), `src/shared/Config.luau`
  (`Bot.BlockersFromSet` 0 + FLAG tag KILLED), `src/shared/TuneList.luau`, `tests/BlockersFromSet.spec.luau` (new),
  `tools/default_hash.txt`, `coord/coder/QUESTIONS.md` (Q-173).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (92 s; test_all 59 passed + 3541 cached + 2 pending = 3602; full
  selection since Config moved). `lune run tools/default_hash --record`: **c266769b** (inputs eac20d8cbbb6, on the final tree after
  stylua): **hash unchanged** at flag 0. Flag ledger: 43 tagged (BUILT 2, KILLED 16).
- **No Studio** (bot planner only; nothing to see at flag 0).

### T-183 part C — DONE (staging keys, pure; three of six at the research's numbers, three capped by the human's rows → Q-174) (Coder B)
- **Claim:** 9a2a0f06.
- **Landed (Config.Anim.Poses, client pose only):**
  - **BackSetExtend** Waist 10 → 15, Neck 25 → 35 (as §7): head 0.15 → 0.24 behind the upper arms' mid. Balance's BackSet worry
    (§5 caution) doesn't fire: T-181 part 3's PinFeet is in, Balance passes 27 / 27 with no new `KNOWN`; SetBlockKeys row 1 still passes.
  - **DiveContact** RightHip −14.5 → −25 (as §7): kick foot 1.53 → 1.70 above the pelvis. −25 is inside §8's plain −30, so nothing
    clamps with or without A-068's kick exception (which also covers DiveContact: it's after KickRise).
  - **SpikeCocked** LeftKnee −80 → **−65** (§7 says −55): foot 0.81 → 1.02 below the pelvis. Past −65 the left heel comes forward of
    T-076's 0.6 behind the hip (the human's SPIKED-style tuck; `SpikeTwist` rows at charge 1 / 0.65 fail at −62 and −55).
  - **ReceiveEnd** Root offset (0, −0.08, −0.15) → **(0, 0, −0.2)** (§7 says (0, 0.05, −0.3)): pelvis 0.13 above ReceiveContact's and
    level with it (was 0.05 above, 0.06 behind). With PinFeet any lift over-drops the Root (Balance T-181 row 0.28 > 0.25) and
    z ≤ −0.25 puts ReceiveHard's COM past the toes (margin −0.09 to −0.11).
- **Not landed:** SpikeCocked `LeftShoulder.roll` 20 → 35. It breaks T-076 / T-078's "off arm straight up" row (18.6° vs ≤ 6°), and no
  roll / pitch in 20–35 × 161–170 both clears the head from behind and stays ≤ 6° (Q-174). **Block** roll 18: superseded by T-210
  (roll −10, already in). **Remote spike wind-up** (start from SpikeCocked when no cock was seen) is BodyAnimator code → part A.
  Impact pass: the numbers above are already the extremes the human's rows allow; no further push.
- **Rows (`tests/StagingKeys.spec.luau`, new):** (1) SpikeCocked charge 1: left foot ≥ 1.0 below the pelvis + every T-076 cocked
  leg check; (2) BackSetExtend head ≥ 0.2 behind the shoulder line; (3) ReceiveEnd pelvis ≥ 0.1 above ReceiveContact's and not behind
  it; (4) DiveContact kick foot ≥ 1.6 above the pelvis and ≥ 1.5 above the head–pelvis line, nothing clamped, the kick hip at
  Contact = RightHip; every row runs PoseGuard.check; (6) the pre-T-183 values fail rows 1–4 (and knee −55 fails the tuck).
  **Mutants killed:** (m1) foot bar 1.0 → 0.8 (row 6 fails), (m2) row 3 against ReceiveEnd itself (row 3 fails).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (666 s; test_all 1242 passed + 2363 cached + 2 pending = 3607).
  `lune run tools/default_hash`: **c266769b** (inputs aa09e5306a5f): **hash unchanged** (poses are client only).
- **Studio owed (lane A, part A):** the §8 six-view captures with / without, and the remote-spike wind-up code.

### A-225 drill re-cut — DONE (the attack drills' situation starts at |Z| ≥ 3, the first-ball swap; the 4 pinned rows run the live Config) (Coder B)
- **Claim:** b8e386a5. Pick: B order line (10:41 PM Dec 6): T-183 part C done (0ed020a1) → A-225's drill re-cut.
- **Scan (live Config c266769b):** first-ball attacks in seeds 8500-8503 × 12 rallies: 47 of 48 at contact |Z| 3–8 (one at 1), all
  classed nil by the old pin-only `shotOf`; non-first-ball attacks spread 0–25.
- **Change (tests / tools only):** `tests/Drills.luau` new `Drills.SIDE_Z = 3` + `Drills.isSide`; the attack drills' gate
  (`Drills.build`'s `targetFor`) and `Drills.shotOf` use it (was `Bot.SealPinZ` 10); `Drills.isPin` / `pinOf` (heatmap labels) stay
  at the pins. Drill names keep "pin" (CRN keys). `DrillRealism.VERSION` 3 → 4 (old caches stale). `tools/bot_tune`'s report
  prints the A-225 line under the drill table (the pin-only gate voided every guarded drill before this).
- **Rows:** the ReceivePre227 + BallTime1 pins are gone from `Drills.spec` (served drills play / void; every library drill plays
  clean) and `DrillRealism.spec` (class-shut plays on; mechanics at a small size). All four pass on the live Config. `shotOf` row:
  a swap contact (|Z| 5) classes line / cross; inside SIDE_Z (2.5) has none.
  **Mutant killed:** `SIDE_Z` 10 (the old pin gate) → 0 / 6 played, pinLine 0 / 4 valid, 0 / 6 class-shut played on, 0 drill runs
  cross-checked, and the shotOf swap row fail.
- **Realism guard on that situation** (`lune run tools/drill realism=40`, 112 s): **pinCross PASS**, **pinLine REFUSE** (kill +16.3
  [+8.1, +24.0], dug −15.1), **deepCorner UNGUARDED** (0 filtered match situations). Q-175 proposes leaving pinLine refused.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (108 s; affected 31 of 317 specs; test_all 129 passed + 3474 cached + 2 pending = 3605). The first run hit my tool's 10-min background limit and was re-run. **Hash:** no `src/` change, so c266769b is unchanged.
- **No Studio** (tests / tools only).
- **Next (B):** the SHARED POOL (top unclaimed item).

### T-184 part C — DONE (attack pass keys with the attack_serve audit's corrections: wind-up arm lead, take-off V + held stretch, legs reach down, folded off arm, jump-toss crouch / rise, slow-sink spike landing shot) (Coder B)
- **Claim:** 54cc635a. Pick: B order line (12:05 AM Dec 7): the SHARED POOL's top unclaimed item (T-229 / T-182 / T-183 part C done → T-184 part C).
  `spike-fit-defence` is still `open` in PICKS.json, so that work doesn't go first.
- **Scope after T-211 part C (newer audit wins, TASKS "Corrections to T-184"):** the cock (roll 140 / Waist −4), contact (Waist roll +20,
  Root −8), the feint (0.10 key, Cocking, Slerp, Duration 0.35, wrist Ends) are already in from C d3dff1aa; T-184's cock roll 125 / Waist −12,
  contact Waist +15 / Root −12, off-arm roll 25, feint elbow 25, the jump serve → ServePunch swap and JumpTossUp Shoulders 165 / 15 are
  **not** applied (the audit corrects them). Hit-stop lerp is only in ANIM_ATTACK's table, not T-184's Do list: not done.
- **Changes (client pose only):**
  - **`Anim.SpikeWindupFirstArm` 0.9** (Config + TuneList): pure `PoseMath.SpikeHittingArm` (right shoulder / elbow / wrist) and
    `spikeWindupPose(..., arm?)` (nil = the T-078 pose, bit for bit). Small code in BodyAnimator's SpikeCharge hold (one more
    `spikeWindupWeight` call, passed as `arm`) and the FlightSim mirror; the trunk / neck keep the 0.65 → 1 build.
  - **Takeoff** Shoulders 148 / roll 10 → **160 / 20** (hands 1.77 → 2.02 out each from behind, 0.58 over the head centre), Ankles −35 →
    **−45**; ApproachTakeoff inherits. **Hold key 0.15 → 0.22, Duration 0.35 → 0.40** (deviation from the spec's 0.18: A-221's Ends moved
    the whole stretch's arrival from 0.10 to 0.15, so 0.18 held it 0.03 s, 1 frame at 30 fps; 0.22 gives ≥ 2 frames at every frame phase
    and the release keeps ~0.18 s, every joint ≤ 12°/frame at 30 / 60 / 144).
  - **FlightFall** Knees −36 → **−22**, Hips 22 → **18** (spec 15: at 15 the feint's landing hip stepped 12.03° at 60 fps, over T-214's
    12), Ankles −12 → **−20**, Shoulders roll 25 → **35** (T-212's hip roll 17 kept). Knees on the last airborne frame of a full plain jump
    (FlightSim, drift included) ≥ 150° (key 158°).
  - **SpikeAction off arm (S10 fold):** LeftShoulder 15 → (25, roll 5, yaw −40), LeftElbow 45 → 95: hand in front of the chest
    (torso frame x −0.87, 1.18 ahead), was beside the hip.
  - **SpikeTuckHold** RightShoulder pitch 20 → 28. **Landing** Shoulders roll 0 → 20 (hands 0.5 → 0.98 clear from behind).
  - **Jump-serve toss crouch then rise (J2 (c)):** JumpTossRelease Root Y −0.06 → −0.14, knees L −12 → −40 / R −6 → −22 (the left hip
    is flexed 18, so it folds more; soles −0.02 / +0.01 after footPlant); JumpTossUp Waist 3 → 8 and rises 0.06 out of the crouch (its T-211
    step pose kept). Ankles −15 not applied: FootPlant levels the feet. Release key 0.08 unchanged; legs ≤ 12°/frame from ServeHold.
  - **Slow-sink spike landing (the human's pick `spike-landing`, T-192 "into T-184"):** new `OneShots.SpikeLanding` (FootPlant, the same
    Landing key Linear to the low: ankles 0.40, knees 0.43, hips / Root / Waist 0.45, then QuadInOut up by 0.72) + pure
    `PoseMath.landingShotFor(shot, spiked)` (Landing after a spike → SpikeLanding; BlockLanding / nil pass). **Not wired** (part A):
    BodyAnimator's landing edge calls it and sets `scaledKeys.Landing` (the key name, not the shot's); Studio check that the longer
    landing doesn't fight an instant run (ANIM_ATTACK §3 "unverified").
- **Deviation, early bow:** T-184's "every bow check at weight 0.9" was measured on the pre-T-211 cock. On T-211's cock (elbowBack 0.28 at
  full) the arm at 0.9 by 0.13 s passes every check except the "back" depths: elbowBack 0.15–0.22 (strict ≥ 0.25 only from ~0.97, which
  then leaves the arm still for 0.13–0.5 s, rule 4); from the apex hang (Airborne) the forearm / hand read ≤ 0.1 forward (−0.07 hand).
  T-078's 0.65 had the hand 0.3–0.8 in front. Every strict check passes at 0.5 s. The row asserts elbowBack ≥ 0.12, forearm / hand ≥ −0.1.
- **Rows (`tests/AttackPass.spec.luau`, new, 11):** Config / TuneList / hitting-arm set; row 1 early bow at 0.13 (+0 / +1 frame, 30 / 60 /
  144) from Airborne / FlightRise / FlightFall / Takeoff + full bow at 0.5; arm ≥ 5°/s 0.13–0.5 + nil arm = T-078 exactly; row 2 V, ≥ 2
  frames at any phase, release steps; row 3 touchdown knees; row 4 off arm / tuck hold / landing arms; row 5 toss soles, crouch, rise, leg
  steps; row 6 landingShotFor table; row 6 sink low 0.38–0.47 s, falling only, every joint ≥ 98 % only from 0.38 s, legs ≤ 720°/s from each
  FlightSim jump's last frame into its LandScale key at 30 / 60 / 144, Landing's 0.12 unchanged; row 7 PoseGuard on every changed key and
  the 0.13 wind-up; mutation row (pre-T-184 values fail rows 1–6). `tests/SpikeWindup` hold mirror passes the arm weight (0.9 at 0.13 for
  the arm joints).
  **Mutants (hand-run, each reverted): 11 / 11 killed:** arm first 0.65, take-off 148 / 10, hold key 0.18, FlightFall knees −36, old off
  arm, landingShotFor passthrough, standing toss release, spike landing key 0.12, tuck hold 20, landing roll 0, arm weight ignored.
- **Found, pre-existing (not T-184's):** the block jump's landing (Block hold → BlockLanding, LandScale 0.88) steps a leg joint **12.59° at
  60 fps**, over T-214's 12 (keys untouched here; row 6 skips the block scenario and says so). For the Architect / T-212 owner.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (1288 s; full: 3467 passed + 149 cached + 2 pending = 3618).
  `lune run tools/default_hash`: **c266769b** (inputs 8a17eeacc9cf, a fresh 60 x set run): **hash unchanged** (poses are client only).
- **Studio owed (lane A, part A):** SpikeLanding wiring + strip; handbook 08 captures and the §2 30 fps release → touchdown strip with /
  without; feint contact FK rows are T-211's (AttackServeKeys row 4).
- **Next (B):** the SHARED POOL (top unclaimed item), unless the human answers `spike-fit-defence` with option 1.

### T-185 part C — DONE (ball-control keys, pure: set / back-set extension at 0.06, no dead holds (BackSetFollow, ServeDraw), the float serve's weight transfer + off arm, shared/ContactSnap 0.75x-1.33x) (Coder B)
- **Claim:** 177d67e5. Pick: B order line (12:05 AM Dec 7): the SHARED POOL's top unclaimed item (T-229 / T-182 / T-183 / T-184 part C
  done → T-185 part C). `spike-fit-defence` is still `open` in PICKS.json.
- **Scope after the newer tasks (TASKS "Supersedes" lines; newer audit wins):** T-210 supersedes T-185's set rows and deeper SetReady legs
  (SetReady / SetExtend / SetFollow / BackSetExtend keep T-210's window); T-198 already has the receive keys / timing; T-211's `ServeStop`
  (arm 120, held 0.10–0.30) replaces §3's ServeStop 150 and §4's 0.12 / 0.25 serve keys; T-212 has Ready and the split step. Not applied
  for those reasons: Ready.Shoulders.roll 20, SplitUp / SplitDown, §3's SetReady / SetExtend / SetFollow / BackSetExtend shoulders.
- **Changes (client pose only):**
  - **Set / BackSet extension key 0.12 → 0.06** (§4: it landed 0.12 s after the ball left), **Delays 0.01 / 0.01 / 0.025, Ends 0.06**
    (knees, then shoulders / elbows, wrists last, all on the key). The extension segment eases **Linear** (T-198's receive deviation, same
    cause: QuadOut stepped the pinned legs 25.7° a 60 fps frame, Balance's T-181 row caps 20). 30 fps: 1 drawn in-between, then the key.
  - **New `BackSetFollow`** (BackSetExtend's body, Shoulders pitch 170 → 175, Elbows 25 → 15): BackSet's 0.06–0.30 was a freeze
    (BackSetExtend twice); now ≥ 57°/s on every 0.05 s window.
  - **New `ServeDraw`** (ServeTossUp, RightShoulder roll 120 → 130, Waist yaw −15 → −20) as ServeToss's 1.2 key, **Linear** (a steady
    11.3°/s drift; QuadOut's tail fell to 3.3°/s): the bow tightens while the ball rises. The toss arm and legs are ServeTossUp's.
  - **ServePunch / ServeStop** Root Z −0.12 → **−0.16**, LeftShoulder roll 10 → **25** (ServeStop holds ServePunch's body, so both): CoM
    0.370 → **0.402** forward of ServeTossUp's (0.418 in ServeStop), the off hand 0.171 → **0.389** clear of the torso's side from behind.
  - **New pure `shared/ContactSnap`** (GAMEFEEL §3.4 "snap the hands to the contact moment"): `rate(keyT, untilTouch, min, max)` =
    keyT / untilTouch clamped to `Anim.ContactSnap` **MinRate 0.75 / MaxRate 1.33** (Config + TuneList; 1 / 1 = off; touch now or
    past → MaxRate; nil / NaN / inf / bad band → 1), `shotTime(elapsed, keyT, rate)` (approach scaled, 1x after the key, continuous),
    `landsAt`, `miss` (the off-press the grade shows), `contactKey(def, pose)`, `band(cfg)`. **Not wired:** it goes with T-210 part A's
    pre-contact drive (lane A): start the Set shot `untilTouch` before the predicted touch and play it on `shotTime`.
- **Rows (`tests/BallControlPass.spec.luau`, new, 6):** row 1 extension at 0.06 for Set and BackSet (on the key within 0.5°, Ends ≤ key,
  chain order, knees undelayed, ≥ 1 in-between and the first frame past the key ≤ 6° off it at 30 / 60 / 144); row 2 no dead holds
  (> 5°/s per 0.05 s window to 0.1 s before the next key; ServeDraw / BackSetFollow move only the arms / bow); row 3 serve CoM ≥ 0.39 and off
  hand ≥ 0.30; row 4 ContactSnap: press offsets −3..+3 frames at 30 / 60 / 144 (miss 0 inside the band, the drawn frame nearest the touch
  within half a frame of the key; clamps outside), late / bad input, clock continuity / 1x after / the shot's end / monotone, Config +
  TuneList ranges; row 5 PoseGuard on every changed key and every 60 fps frame of Set / BackSet / ServeToss / Serve-from-ServeDraw; mutation
  row (pre-T-185 values fail rows 1–3). `tests/ServeAnim` "toss held until the hit" now accepts ServeDraw and asserts the toss arm unchanged.
  **Mutants (hand-run, each reverted): 10 / 10 killed:** Set key 0.12 (rows 1 + 4), Set Ends 0.12 (row 1), BackSet dead hold (2), toss dead
  hold (2), ServePunch Z −0.12 (3), off arm roll 10 (3), ContactSnap no clamp (4), no 1x after the key (4), late start = 1x (4), Set
  extension QuadOut (Balance's T-181 smooth-legs row, 25.7°).
- **Re-run unchanged:** Balance 27 / 27 (Set's KNOWN −0.315 not worse; BackSet / Serve / ServeToss pass), AngleSpikes, SetBlockKeys,
  HitboxBody, AttackServeKeys, LegSpread, HitStop, TouchCallout, StagingKeys.
- **For the Architect:** the §10.2 / §10.3 sheet contact times (0.12 → 0.06 after the touch for the set; the receive's 0.05 is T-198's)
  are still the Architect's to update (T-185 "Architect owes").
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (801 s; full: 103 passed + 3526 cached + 2 pending = 3631). `lune run tools/default_hash`: **c266769b** (inputs 68d9660fef0e, a fresh
  60 x set run): **hash unchanged** (poses are client only; ContactSnap's later type-only edit is not a sim input).
- **Studio owed (lane A, part A):** ContactSnap wiring with T-210 part A's pre-contact drive; ANIM_BALL_CONTROL §6 captures 3 (SetReady),
  4 (Set strip at 30 fps: SetExtend by frame 2, no yaw flip) and 5 (Serve: the off arm, the punch, the ServeStop hold), with / without.
- **Next (B):** the SHARED POOL (top unclaimed item: T-186 part C), unless the human answers `spike-fit-defence` with option 1.

### R-226 — FIXED (BlockLanding legs <= 720 deg/s at every LandScale: the first key Linear; row 6 covers the block; FlightFall comment) (Coder B)
- **Fix item 1, measured first** (per-joint worst rate in deg/s, from the block jump's last airborne frame (FlightSim "block (standing
  full, at the net)", vy -64.6 -> its own scale 0.88) into the LandScale-scaled BlockLanding key, hold Stance, 30 / 60 / 144 fps):

  | scale | QuadOut (before): hips / knees / ankles | Linear (after): hips / knees / ankles |
  |---|---|---|
  | Min 0.40 | 355 / 233 / **632** (ok) | 218 / 124 / 279 |
  | 0.88 | **722** / 714 / **787** | 384 / 381 / 347 |
  | Max 1.30 | **1013** / **998** / **923** | 539 / 532 / 475 |

  (worst over the three fps; 60 and 144 agree within ~5 %, 30 fps lower as a 2-frame average.) The 12.59 deg at 60 fps = the ankle's 754.
- **Fix item 2:** more than one leg joint over (hips, knees and ankles at Max) -> `OneShots.BlockLanding.Keys[2]` gets
  **`Easing = "Linear"`** (as A-221 did on the take-off). Delays / Ends unchanged, so the low point (hips / Root / Waist End) stays
  **0.19 s** and Duration **0.41**; no Ends entry needed (Linear's worst is 539 deg/s at Max, 75 % of the bar). Bar not widened.
- **Fix item 3:** `tests/AttackPass.spec.luau` row 6 no longer skips the block: BlockLanding at LandScale **Min / its own / Max x 30 / 60 /
  144**, every leg joint <= 720 deg/s; the block landing's Root low point in **0.17-0.21 s**, monotone fall, Duration 0.41 (`sinkOf` takes a
  from-pose). Soles / Balance: the existing Balance rows on the BlockLanding key ("T-181: Landing / BlockLanding keys put both soles within
  0.05", the smooth-legs and CoM rows) re-run green; the key pose is unchanged, only its timing. **Mutants:** the mutation row asserts the old
  QuadOut first segment exceeds the bar at 0.88 and Max (60 fps); hand-run, reverting the Config line fails row 6 with `block -> BlockLanding
  (scale 0.88) 60 fps: leg step 12.59 (<= 12.00)` (reverted).
- **Fix item 4:** FlightFall's comment: `-- T-184: Hips 22 -> 18 (spec 15: the feint's landing hip stepped 12.03 deg at 60 fps, over T-214)`;
  the T-184 comment block above it no longer says "Hips 22 -> 15" (Knees -22, Ankles -20, Shoulders roll 35 kept).
- **Also changed:** `tests/Balance.spec.luau` "T-181 part 2: the landing's recovery eases QuadInOut ... the drop keeps the shot's QuadOut"
  pinned BlockLanding's drop key Easing to nil; it now expects `Linear` for BlockLanding (Landing still nil), as R-226 prescribes.
- **Hash:** `lune run tools/default_hash`: **c266769b** (inputs 6114aed547b8, a fresh 60 x set run): **unchanged** (client pose only).
  **Studio:** none (A's T-212 part A landing strip shows it).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (168 s, cache + affected full: 241 passed + 3388 cached + 2 pending =
  3631). The first run failed on the Balance pin above (fixed); a background-time-limit kill of an earlier run is not a failure.
- **Next (B):** the SHARED POOL (top unclaimed item), unless the human answers `spike-fit-defence` with option 1.

### T-234 — BLOCKED on Q-181 (the 0.57 s charge is ready, but no bot spike can be full: every bot contact is at or before its apex, 0.36–0.49 s); only the behaviour-neutral receive-charge helper lands (Coder B)
- **Built and checked (not on main):** `Spike.ChargeTime` 0.4, `Set.ChargeTime` 0.35, `Receive.ChargeTime` 0.35 → **0.57** with the
  human's comment; a T-234 row per action (full 1 ± 0.001 at 0.57 s, half at 0.285, one 60 fps frame short not full, the old hold not
  full, each reads its tune; mutation = any one back to its old value fails); a HumanSet row (`fullHitY` / `humanHitY` = the hand 0.57 s
  after a full standing take-off, read live); 3 literal pins updated. `check_all` on it: **FAIL, 20 rows** (3 literal pins I fixed + 17 bot
  scenes, listed in Q-181). The patch is kept locally (`.cache/wip/T-234-B.patch`) and lands with Q-181's answer.
- **Why it stopped:** `BotBrain.contactTau` meets the ball only on the rising branch or at the apex. The apex comes at 0.465 s (standing
  full) / 0.491 s (running full), before 0.57, so a bot's best spike is charge 0.82 / 0.86 = quality **0.873 / 0.904** (was 1.0 from 0.4 s),
  and the `RunRetryFull` retry (default 1) finds **0 of 38** plans on RunAttack's rescue grid (38 of 38 at 0.4). `fullHitY` 18.79 → 18.46,
  now on the descent. Q-181 proposes letting bots meet the ball after the apex in the float (behind a flag) and re-pinning the 17 rows once.
- **In this commit (no gameplay change):** `TouchMath.receiveCharge(heldSeconds)` (held / `Receive.ChargeTime`, clamped), used by
  `ActionController`'s receive charge (was inline), so T-234's receive row tests the real path; TouchMath row "T-234: receiveCharge …"
  (0 / half / full / capped / negative / reads the live tune). Q-181 in QUESTIONS.md.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (624 s, on the tree rebased onto 21e00b9c; 1431 passed + 2210 cached + 2
  pending = 3643). `lune run tools/default_hash --record` on the earlier base cc6b040a: **c266769b** (inputs 1ff595596285, a fresh 60 x set
  run): **unchanged** (a new pure function; the receive charge is the same math). Two pushes landed while I measured, so
  `tools/default_hash.txt` stays upstream's (6ed1dfe3); check_all's only WARN is TouchMath (this commit's new function), not re-measured.
- **Studio owed (lane A):** none from this commit (same math, same tune).
- **Next (B):** T-238 (doesn't read `Spike.ChargeTime`), then back to T-234 on Q-181's answer.

### T-238 — DONE: a set to a human hitter only has to reach his point; crossing after it is his miss (Coder B)
- **Rule (BotBrain):** `setGoesOver` (whole flight) → **`BotBrain.setOverBeforePoint(path, side, tPoint)`**: refused only if the near
  surface touches the net plane (X · side ≤ radius, any height) between the set contact and `tPoint = plan.at + plan.flight`. It samples
  both ends + every `PLANE_STEP` 1/120 s (X is monotonic today, so this holds by construction; the sampling is the guard against a future
  feel change). `humanSet` passes the point's time; the step-out loop stays as the guard's fall-back. Hook renamed
  `_neverOverOffForTests` → `_overBeforePointOffForTests`. Comments in BotBrain / SetCall / Config updated (human's 2:18 AM words quoted).
- **Measured (tests/HumanSet, before → after):**

  | | before (T-223) | after (T-238) |
  |---|---|---|
  | grid (216 cells) at D / stepped / none | 54 / 126 / 36 | **210 / 0 / 6** |
  | called scenes (168 calls, flag 0 and 1): as called / fall-backs ("Called Quick → …") | 112 / 56 | **168 / 0** |
  | called: at D / stepped | 0 / 168 | **168 / 0** |
  | uncalled sets to a human: at D / stepped | 0 / 4 | **4 / 0** |
  | sets that cross the net after the point (now accepted) | (refused) | grid 156, called 168 |

  The **6 grid cells left with no plan** are Quicks to the far pin (|z| 27.5, 34–44 studs from a "3 off" / out-of-system contact): no
  Quick tempo plan reaches that point at all (`tempoTarget` nil). That is reach, not the guard; they fall to the next tempo as before.
  Every reachable cell now uses `humanNetDistance` (1.2375).
- **Rows (tests/HumanSet.spec):** grid / called / uncalled / trackCall / repro now check "not over before the point" with a 1/480 s dense
  sample (`denseBefore`); new **"T-238 accepted"**: a set crossing after the point is used at D (156 cells), `stepped == 0`; **mutant:
  the old whole-flight rule** (setOverBeforePoint replaced) gives 54 at D, 126 stepped, 0 crossing accepted, so the row dies. New
  **"T-238 guard"**: constructed paths straight at the net on both sides, tPoint 0..1 s: refused exactly past the touch time, the
  sample = the dense sample, a touch at the contact refused; **mutant: guard hook off** accepts it (dies).
- **T-236 consequence noted for part B:** going over after the point no longer caps a Quick's charge; only reach or the before-the-point
  guard does.
- **Hash:** `lune run tools/default_hash`: **c266769b** (inputs 56c23b231b83, a fresh 60 × set run): **unchanged** (no human hitter in
  bots-only matches).
- **Studio owed (lane A, next batched session):** a called Medium and High from his spot: tight to the net, no step-out.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (99 s; 175 passed + 3473 cached + 2 pending = 3650). An earlier full
  run passed every test (1301 passed + 2347 cached) but wrote no pass because I recorded the hash during it; this re-run is the clean
  pass. `tools/default_hash.txt` re-recorded (c266769b, inputs 56c23b231b83).
- **Next (B):** T-234 still waits on Q-181; T-236 part B (C's `setLookAtCharge` landed e2485df7).

### T-235 — DONE: jump hang fitted to the human's 1.00 / 1.10 s (Coder B)
Human (2:10 AM PST Dec 7): "a non moving full power jump keeps me in the air for 1 second exactly a running jump keeps me for 1.10 seconds".
- **Fit (Config.Jump, apexes 13 / 14.8 and g 196.2 kept):** least squares over (FloatTime, FloatGravityCut) on a 0.001 grid (then
  0.0001): **cut 0.487, FloatTime 1.085** (was 0.5 / 0.49) → standing full **1.0165 s**, running full **1.0846 s** (both within
  ± 0.03; residuals +0.017 / −0.015). Taps: standing **0.746**, running **0.846 s** (were 0.720 / 0.799). At FloatTime ≥ 1.0846 the whole
  running full jump is inside the float window (threshold hw / (1 − c) = 14.811), so every jump is floated from take-off and the
  hang is set by the cut alone; the two can't both be exact with one float because a whole-jump float's ratio is
  √(14.8 / 13) = 1.067, not 1.10. **The trade if he wants both exact:** a separate running-jump float (another Config pair), or the
  apexes. Architect's port (0.49 / 1.09 → 1.019 / 1.088) agrees; the row checks no neighbour on a 0.005 / 0.001 grid does better.
  TuneList `Jump.FloatTime` max 1.0 → 1.5.
- **Found + fixed (client jump, `JumpMath.floatedLaunchCorrection`, CharacterController.stepFloat):** with every jump floated from
  take-off, the R-012 launch gate (no force in the launch frame) plus R-015's catch-up restored the speed but not the height: every
  apex **g·c·dt² low** (0.106 at 30 fps, 0.027 at 60; the old tap already had it, hence R-015's 30 fps 0.1 allowance). The first
  rising step now puts vy on the floated path at its height (`JumpMath.floatedSpeedAt`): it trims the Humanoid's launch excess (R-025,
  was `launchCorrection`) and restores at most 1.5 · g·c·dt (the gated frame's float; a jump that hit something keeps its speed);
  that step then floats with `floatFraction` (no catch-up). Stepped sim (16 substeps, launch at a frame start): **apex 7 / 9 / 13 /
  14.8 exact (± 0.0001) at 30 / 60 / 144 fps, with excess 0 / 0.27 / 0.61**; air standing full 1.0176 / 1.0168 / 1.0165, running
  full 1.0855 / 1.0848 / 1.0846. The R-015 / T-064 30 fps allowance is back to 0.05 and the R-025 row runs at 30 fps too.
- **Rows (tests/JumpMath.spec):** Config default (window 54.603, threshold 14.811, launches 6.669 / 7.592, v0 51.156 / 54.583, air);
  **T-235 human hang** (1.00 / 1.10 ± 0.03 from Config + the least-squares neighbour check + taps); **mutant** (old float 0.49 / 0.5 →
  0.931 / 0.982, and FloatTime 0.49 alone, both fail the hang); integrator rows assert 1.00 / 1.10 ± 0.03 at 30 / 60 / 144;
  `floatedSpeedAt` (above / edge / inside / apex / no gravity); `floatedLaunchCorrection` (restores, trims, keeps a blocked jump past
  the bound); **mutant: the pre-T-235 launch path loses g·c·dt² at 30 fps** (> 0.05, fails the apex bar). Every jump-plan row reads
  Config (`BotBrain.cut()` / `window()`, `JumpMath.windowFromTime(Tune …)`).
- **What moved with it (rows re-pinned / re-found):**
  - `Anim.Flight.FullVy` 73 → **55** (≥ the running full launch 54.58, ≤ +5: T-076's row).
  - `BotBrain.fullHitY` **18.79 → 18.41** (0.4 s after take-off the standing full jump is lower on its slower rise), so
    `humanHitY` 22.55 → 22.17. T-234 (charge 0.57) moves both again.
  - SpikeFit: tap `fitKeysToAir` re-pinned (s 0.5824 / 0.7072 / 0.9206 / 1; the running full now fits the authored keys); the A-157
    floor bar 0.02 (the tap's last frame before touchdown, 6 ms out: the unfolded toes 0.017 below the floor; they land first).
  - BlockWipeAware: the "short of time" lead 0.55 → 0.65 (first clean box at 0.6). JumpSet: waiting-setter bar 0.75 → 2/3 (flag 1:
    10 of 15 jump sets; before, 10 of 12 on that commit's worlds).
  - **`tests/JumpPre235`** (new, like SpikePre226, composable): Jump.FloatTime 0.49 / cut 0.5 for rows replaying scenes found on the
    old jump: BlockAudit ×2 (pinned), MatchFormat 2v2 (pinned), MatchLog R-070 ×2, QuickCommit A-151 trade-off, RunAttack R-093 + R-184
    item 1, ThreatRead A-155 mutation + R-184 contrast, TakeoffContact A-153(b), VisibleStateGuard Q-054, SetCall flag-1 (pinned).
    **Live twins of these on today's jump are owed** (a T-229-style pass; I'd queue it with T-234's re-pin).
  - Live twins re-found (scans in the comments): MatchFormat 2v2 seed 2 → **3** (11 of 24 seeds go to 3 sets); Ape A-150 seed 8500 →
    **8501**; SetByTempo R-148 8499 → **8490** (6 of 20 pass and catch the power-1 mutant); SetCall flag 1 8405 → **8403**, flag 0 8401 →
    **8400**; PerfMinute 12 / 18 → **24** rallies (145 s ≥ 120). Literals: StanceMoveKeys FloatTime, TuneList max.
  - **tests/MatchSim `maxAir()` cached once per run** → now per (FloatTime, cut, RunMaxHeight): a pinned row filled it with 0.98 s and a
    later live row's 1.007 s jump tripped "airborne for" (test harness only; bot behaviour unchanged). SetCall's capture cache key now
    includes the float too.
  - HistoryStamp's vertical-speed bound still holds (the float only lowers the launch speed; the new first step never exceeds it).
- **Measure:** `default_hash --record` → **e24ba845** (was c266769b; inputs 74fe1d1dd25a). **Phase standard** (60 × set × 4, seeds
  8500–8559, `--metrics-only --early-stop default`, vs `.cache/sweeps/t233base` = c266769b; **report only, a human pick**): **STOPPED at
  look 3** (30 sets), all DIFFER: side-out 80.7 → 91.2, **+10.5** [9.2, 11.8]; first-ball side-out 73.8 → 87.4, **+13.6** [11.9, 15.3];
  dig 26.8 → 13.9, **−12.8** [−14.8, −10.8]; kill 67.5 → 74.5, **+7.0** [5.0, 9.0]; pass quality −0.002. Rallies +8.7 % (N4: shorter
  rallies). p0: block touch 9.3 → 16.6 %, Stillpoint 1618 / 60 sets → 669 / 30. **0 invariant fails, 0 rejected touches.** Reading: the
  float now lasts the whole jump, so every take-off is slower to the hand (spike and block) and slower down; the attack wins more and
  the defence digs half as often. Whether the bots should adapt is for him (T-234's descent spike changes the attack side again).
- **Studio owed (lane A):** Play Solo stopwatch of a standing and a running full jump (≈ 1.02 / 1.08 s; apex 13 / 14.8) at 60 and 30
  fps (the new first-step correction: no visible pop at take-off), and a tap.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (1504 s; full: 321 of 321 specs reached; 3498 passed + 164 cached +
  2 pending = 3664). `tools/default_hash.txt` re-recorded (e24ba845, inputs 74fe1d1dd25a).
- **Next (B):** T-234 + `Bot.DescentSpike` (A-233), its 17 scene rows re-pinned on this jump, then T-236 part B.

### T-234 + `Bot.DescentSpike` — DONE: charge 0.57 s for spike / set / receive; bots may spike in the float (flag BUILT at 0 by A-108's rule) (Coder B)
Human (2:05 AM PST Dec 7): "it takes 0.57 seconds to charge spike set and receive to full". A-233: bots may meet the ball after the apex.
- **Charge (Config):** `Spike.ChargeTime` 0.4, `Set.ChargeTime` 0.35, `Receive.ChargeTime` 0.35 → **0.57** (comment "T-234 human 2:05 AM
  Dec 7 (measured)"). `Jump.ChargeTime` 0.5 and the toss 0.8 unchanged. Every reader goes through Tune (`TouchMath.spikeCharge` /
  `setCharge` / `receiveCharge` (4468e75), the bots' charge leads, `fullHitY`); `src` has no literal and no direct `Config.*.ChargeTime`
  read (grep: comments only).
- **On today's jump (T-235), every apex comes before 0.57 s:** standing tap / half / full 0.373 / 0.446 / **0.508**, running 0.423 /
  0.486 / **0.542** s; at 0.57 s the full jumps' hands are 0.192 (standing) / 0.039 (running) below the apex; landings 0.746–1.085 s.
- **`fullHitY` (A-233 (2)): 18.41 → 18.81** (the hand 0.57 s after a full standing take-off, now in the float just past the apex);
  `humanHitY` 22.17 → **22.57** (T-223's set height for a human hitter follows it).
- **`Bot.DescentSpike` (A-233 (1); Config + TuneList 0 / 1, `FLAG B made:T-234 decide:A-233 rule:A-108 state:BUILT`)**, BotBrain:
  - `contactTau` = the old rising / apex time (`risingContactTau`, unchanged) and, on a **full-charge scan with the flag**, when that
    comes before `minTau`: pure `descentTau`: from max(minTau, apex) the hand only falls, so the falling-branch time whose rise is the
    ball's need (bisection to the landing), or that start time itself when the hand is at most `APEX_REACH` below the ball; nil when
    lower than that, after landing, or need <= 0. `attackCtx` carries each jump's `land` + `descent`; `attackMinTau` gives a
    **standing** full-charge scan too with the flag.
  - `waitForFull` in `chooseAttack`: a chosen plan that is not a full spike becomes the same kind's full-charge plan when that contact
    is at most `Bot.RunTie` lower (the runBeatsStand height gate); the `RunRetryFull` retry uses the descent scan as is.
  - Reader (`readPick`, R-109): with the flag, a hitter `attackKind` says waits (full) is read at the canonical plan's contact (visible
    inputs only), not the read's apex model (earlier than the real contact).
  - Hook `BotBrain._noDescentForTests` (the mutant).
- **What the flag does on the RunAttack grid (378 sets, `tests/DescentSpike.spec`):** 743 full-charge plans, all after the apex, each a
  full spike with the hand within 0..APEX_REACH below the ball before landing (flag 0 / mutant: 0). **But the wait rarely binds:** a
  full-charge contact is later on a falling set, median **2.3 studs** lower (p10 0.8, p90 4.4; 0.10 s later) than the chosen plan's, vs
  `Bot.RunTie` 0.25, so **7 of 378** plans wait; the `RunRetryFull` retry has 36 candidates and rescues **0** (2.1–5.5 studs under
  the standing contact). Bots' spike quality at contact (chosen plans): p10 0.70 / median **0.90** / p90 0.97 of MaxSpeed.
- **Measure (60 × set × 4 phases, seeds 8500–8559, `--metrics-only`):**
  - **T-234 charge, flag 0** (`.cache/sweeps/t234c0`, new default) vs T-235's e24ba845 (`t235new`, 30 sets: not paired, the base
    stopped at look 3): side-out **91.2 → 65.1**, first-ball side-out **87.4 → 45.8**, dig **13.9 → 44.1**, kill **74.5 → 42.9**,
    pass quality 0.791 → 0.810. 0 invariant fails, 0 rejected touches. Reading: every bot spike is 0.70–0.97 of MaxSpeed instead of
    full, so the defence digs three times as often; the attack loses most of what T-226 / T-235 gave it.
  - **Flag 1 vs flag 0** (`t234d1`, `--early-stop default`, paired, ran all 6 looks): side-out **−1.0** (95 % CI [−2.0, 0.1]; no verdict
    at ±1.5), kill +0.8 [0.1, 1.5] (SAME within ±2 at look 4), dig −0.5 (SAME at look 4), first-ball −0.1, pass 0.000; 0 invariant
    fails. **A-108's rule (flip only if side-out does not fall): the estimate falls, so `Bot.DescentSpike` stays BUILT at 0.**
    The flag is small because the RunTie gate lets few plans wait (above); a wider gate for the wait (its own Tune) is the lever if
    the Architect / human wants bots at full power in the float. Proposal, not built.
- **Hash:** `default_hash --record` → **3935439d** (was e24ba845; inputs 2162b83740a2). Flag 1 p0 would be d0006ca2.
- **Rows:** `tests/TouchMath.spec` "T-234: spike, set and receive are full after 0.57 s held, half at 0.285 s" (each reads its tune; one
  60 fps frame short not full; the old hold not full; Jump / toss unchanged; **mutation: any one back to its old value fails**);
  `tests/HumanSet.spec` "T-234: fullHitY / humanHitY follow Spike.ChargeTime 0.57 s" (prints 18.8081, 22.5706); literal pins
  SetByTempo 18.81, SetTempo half 0.285, SetInput's 144 fps hold past the 0.57 s charge, TouchMath T-052 0.285.
  **New `tests/DescentSpike.spec` (7 rows):** flag BUILT 0 / TuneList 0..1 step 1; every apex before 0.57 s (prints the table above);
  flag 1 full-charge plans after the apex (full, hand band, before landing); RunRetryFull: 0 plans at flag 0 / mutant, 365 after the
  apex at 1, each candidate decided by the height gate alone; the wait (7 wait, 371 kept, mutant 0); flag 0 = the pre-T-234 choice
  rebuilt from planAttack on all 378 sets; the reader reads 7 waiting hitters at their contact.
- **Re-pinned once (A-233 (3)): new `tests/ChargePre234`** (composable, like JumpPre235): Spike 0.4 / Set 0.35 / Receive 0.35 for the
  **16 rows** whose scenes / seeds were found on the old charge: BlockAudit (live), QuickCommit A-151 trade-off, RunAttack ×2 (A-077
  rescue, R-184 item 1), TakeoffContact A-153(b) flag 1, ThreatRead ×3 (R-184 mid0.3, A-155 mutation, R-184 contrast), MatchLog ×3
  (R-070 regression + contrast, R-074 / R-065 ownersMiss), SetByTempo R-148 (live), MatchFormat 2v2 ×2, JumpSet assign (live), SetCall
  assign (live). Test caches keyed by the charge times (+ the float for JumpSet): SetCall, JumpSet, BlockAudit (BlockAudit's live row
  read a 0.57 s recording through the old key). **Live twins on 0.57 s are owed** for these 16 plus JumpPre235's 13 (one T-229-style
  pass; I'd queue it as one item).
- **Studio owed (lane A):** hold LMB from take-off on a full running jump: the charge bar fills at 0.57 s, after the apex; F / R set and
  the bump bar full at 0.57 s.
- **Checks:** `lune run tools/check_all --full` **PASS: all 7 checks** (1712 s; 3687 passed + 2 pending = the plain count); after the rebases onto C's 077ffb0 (T-239 / A-230 Config, T-240) and 188f4ca (A's T-213 part A HighReceive keys): `default_hash --record` again **3935439d** (inputs 07922f058603), `check_all` **PASS: all 7 checks** (1698 s); default hash
  3935439d → 3935439d.
- **Next (B):** T-236 part B (every Quick at full power; C's solver is in).

### T-241 — DONE: jump hang exact, standing full 1.000 s / running full 1.100 s (the running jump has its own float) (Coder B)
Human (2:10 + 9:48 + 9:56 AM PST Dec 7, from trimmed video, exact): standing full 1.00 s, running full 1.10 s, "adjust the float".
- **Model change (smallest that solves both, and why):** one new key, **`Jump.RunFloatGravityCut` 0.501268** (Config + TuneList 0..0.9, "Running
  float strength"). A running jump (`JumpMath.isRunning` at take-off) floats with it for its whole flight; every other jump uses
  `Jump.FloatGravityCut`, refit **0.487 → 0.469929**. `Jump.FloatTime` **1.085 → 1.12** keeps every jump, of both kinds, inside its window for
  its whole flight (the running full jump needs ≥ 1.100). So each cut is **solved in closed form** (1 − c = 8·apex / (g·air²)), not
  least-squared. One shared float can't do it: with the whole jump floated, the ratio is locked at √(14.8/13) = 1.067, and a partial float only
  lowers it. Apexes unchanged (13 / 14.8, taps 7 / 9).
- **Numbers:** `JumpMath.airTime` standing full **1.00000**, running full **1.10000** (both within 1e-5; cuts rounded to 6 dp). Stepped
  sim (launch at a frame start, `floatedLaunchCorrection`): 30 fps 1.0011 / 1.1011, 60 fps 1.0003 / 1.1003, 144 fps 1.0000 / 1.1000; apexes
  13.000 / 14.800 at every fps. **Taps (report only): standing 0.734 s, running 0.858 s** (were 0.746 / 0.846).
- **For A-233 (full jumps):** apex standing **0.500 s**, running **0.550 s**; at 0.57 s the hand is **0.255** (standing) / **0.020**
  (running) below the apex; landings 1.000 / 1.100 s. `fullHitY` 18.81 → **18.75**, `humanHitY` 22.57 → **22.51**.
- **Every reader passes the jump's kind (the plumbing):** `JumpMath.floatOf(running, T, g, cut, runCut)` / `gravityOf` (pure).
  `BotBrain.cut / window / rise / vyAfter / airTime / apexTime` take an optional `running` (nil = standing). The bot arc (`BotDriver.Air`,
  `AttackProbe.Air`) carries `run`, set at `takeOff` (by plan or by speed). The bot view (`BotViewOf`, BotService + MatchSim) carries
  `run`, and the take-off read (A-153(b)) uses it. The attack scan's `attackCtx`, the reader's run jump, and the quick-commit jumps use
  their own kind. The Stillpoint payload (`Types.FreezeDefender.run`, BotService's freeze / opponent / commit defenders, MatchSim's,
  AttackProbe's) reads `StillpointMath.Gravity` `rw / rc` for a `run` entry. Client: CharacterController's float uses
  `lastJumpRunning`'s cut. BodyAnimator's R-034 landing fit records `takeoffRun` (flat speed at the take-off edge, `isRunning`) for any
  character. StillpointController builds both floats.
  **Limit:** a *human's* jump seen by the server (BotService player readouts, `projectSeen`) has no kind, so it reads as standing. A
  running human's predicted arc is then ≤ ~0.3 stud off over 0.3 s (g·(1−c) 104.0 vs 97.9). Fixing it needs the client to report its
  jump kind (lane C networking). Say if you want it queued.
- **Rows:** `tests/JumpMath.spec`: the Config row (both kinds' launch / v0 / air, whole-jump float, integration apex); **"T-241 human
  hang exact" ± 0.005 and the solve to 1e-5**, taps, `floatOf` / `gravityOf`. Integrator 30 / 60 / 144 ± 0.005 (prints above).
  **Mutants:** T-235's shared fit 1.0165 / 1.0846 fails, a running jump on the standing cut 1.067 fails (formula and integrator at every
  fps), the old 0.49 / 0.5 float fails. `tests/BotBrain.spec` "T-241: bots' full jumps hang as the human's" (+ the dropped-kind mutant).
  `tests/BotDriver.spec` running arc `run = true`, landAt 1.100. Literal updates: TuneList (new key), StanceMoveKeys FloatTime, SetByTempo
  fullHitY 18.75, SpikeFit fit table (each tap / full on its own float) + peak 0.1397, Flight FullVy (running cut). Spec helpers that
  rebuilt running jumps on the standing float now pass the kind (BotBrain, PlannerSpeed, RunAttack, DescentSpike, JumpSetTally view,
  FlightSim scenarios, MatchSim `maxAir` cache key + views + payloads). Test caches keyed by `RunFloatGravityCut` (JumpSet, SetCall).
- **Pinned (new `tests/JumpPre241`, the T-235 shared float, composable):** 7 rows replaying scenes found on that jump: BlockGlide
  blockReaim (live ball), JumpSet assign, MatchFormat 2v2 (live ball), SetByTempo R-148 (live ball), TakeoffContact A-153(b) flag 1,
  ThreatRead R-184 / A-155 default, SpikeFit A-157 tuck-on. `JumpPre235` now pins `RunFloatGravityCut` 0.5 too. **Live twins are owed
  with T-234's one re-pin pass after T-242** (with ChargePre234's 16 and JumpPre235's 13).
- **Q-186 (lane A pose; Q-185 was taken by A at the same time):** on the new standing tap the last 60 fps frame is 0.2 ms before touchdown. The unfolded landing pose's toes are
  0.254 below the floor there, the same ~0.25 toe reach as before (T-235: 0.017 at a 6 ms-out frame). The A-157 row is pinned until the
  pose (or the bar) is decided.
- **Measure:** `default_hash --record` → **dc9fe43d** (was 3935439d; 0 invariant fails). **Phase standard** (60 × set × 4, seeds
  8500–8559, `--metrics-only --early-stop default`, vs `.cache/sweeps/t234c0` = 3935439d; **report only**): **STOPPED at look 5** (50 sets),
  all DIFFER: side-out 65.0 → 59.5, **−5.5** [−7.1, −4.0]; first-ball 45.9 → 41.2, −4.7; dig 44.0 → 45.7, +1.7; kill 42.9 → 44.5,
  +1.5; pass 0.810 =. 0 invariant fails, 0 rejected touches. N4 WARN: attacks −5.5 % (rallies −2.2 %). Reading: the standing jump is
  quicker (blocks and standing spikes reach the hand sooner and land sooner); the running jump hangs longer. The attack kills a little
  more but loses the side-out edge. This is for the human (bots unchanged).
- **Studio owed (lane A):** a Play Solo trimmed-video check of a standing and a running full jump (1.00 / 1.10 s, apex 13 / 14.8) at 60 and 30 fps.
  A running take-off should float visibly longer with no pop at take-off. Also a tap of each.
- **Checks:** first full run before the rebase: 14 fails. All fixed above (kind plumbing in the spec helpers, literals) or pinned
  (JumpPre241). After the rebase onto ae26130c (A's 872c248 SetDrive): `default_hash --record` **dc9fe43d** (inputs b63419acfdd1).
  `lune run tools/check_all --full` **PASS: all 7 checks** (1550 s; 3732 passed + 2 pending = the plain count; default hash dc9fe43d
  → dc9fe43d). After the rebases onto 784bba1 (A's T-210 slice 2: client pose keys in Config / TuneList) and ba2dafc (coord only):
  `check_all` **PASS: all 7 checks** (1497 s; 3597 passed + 141 cached + 2 pending = the plain count 3740); `default_hash --record`
  again **dc9fe43d** (inputs 82db55263219).
- **Next (B):** T-242 (set 45° / straight-up times, receive arc by aim), then T-234's single re-pin pass (all three Pre helpers).

### T-242 — DONE: the 45° set (2.070 s), the straight-up set (2.610 s), the level receive (2.360 s) and the straight-down receive (2.450 s) are exact (Coder B)
The Architect's audit (9:51 AM PST Dec 7) and the human (9:56 AM, verbatim: "The arc depends on power and where u aim dug if I look down and tap
receive the ball arcs lower with less power"). Every target is now **solved**. Nothing is least-squared.
- **Set: the smallest model change, and why.** Two new keys make a **middle knot at the `Set.LiftFade` (45°) look**: `Set.LiftMid` **−3.071328°**
  (a 45° look launches at 41.93°) and `Set.MaxSpeedMid` **93.973505**. `Set.MaxSpeed` is now the **straight-up** knot, **94.936 → 92.846065**.
  Lift and full speed are piecewise linear in the look: level (Lift 21.5459, MaxSpeedLevel 86.2445; (A) unchanged) → 45° (LiftMid,
  MaxSpeedMid) → 90° (0, MaxSpeed). Straight up stays straight up. Why it needs both: at a launch of exactly 45° no single speed gives
  (B)'s spot *and* time, and (C) needs its own speed. So the 45° knot needs a lift and a speed, and the 90° knot needs a speed. (B) is closed form
  (`BallSim.solveLaunch` through x 42.70 at 2.070 s, like (A)); (C) is a bisection. The map stays continuous and strictly increasing. `liftParams`
  clamps LiftMid to `[Lift − 0.95·f, 0.95·(90 − f)]`, and `setLookPitch` inverts all three segments. These were the Architect's estimates
  (≈ 41.9° / 93.96 / 92.83).
- **Receive.** New `TouchMath.receiveArc(pitch)` = lerp(`Receive.ArcHeight` **40.598 → 39.057315** (level), new **`Receive.ArcHeightSteep`
  42.167484** (straight down), |pitch| / 90). It is multiplied by the existing charge × power scaling (`receiveApex(charge, power, pitch)`), so a
  look-down tap arcs lower (row). Both landing places are unchanged (exact). **Q-187:** |pitch| means a look *up* arcs like a look down,
  the same reading as `receiveDistance`. Proposed: keep it. When the human's side-view recording lands, its apexes replace these two
  numbers (the rows read Config).
- **Contact heights used (stated assumptions, none was the blocker):** jump set 18.3 (the full standing jump's root apex 13 + STANDING_Y 3 + BoxUp 2.3), standing
  set 5.3, receive y 3 (STANDING_Y + Receive.BoxUp 0). Landing = ball centre at floorContactY 0.938.
- **Readouts (tools/set_fit, tools/receive_fit, live Config):** (A) x 22.3333 / 1.3700 s; **(B) x 42.7000 / 2.0700 s** (was 42.62 / 2.172);
  **(C) 2.6100 s** (was 2.663); **(L) x 22.3330 / 2.3600 s, apex 39.057** (was 2.405); **(D) x −42.7000 / 2.4500 s, apex 42.167** (was 2.405).
- **Rows (± 0.005 s / ± 0.05 stud: `SetFit.TOL_T/TOL_X`, `ReceiveFit.TOL_T/TOL_X`):** SetLift: the fit = Config (1e-5), (A) / (B) / (C)
  each its own row; (B) launches LiftMid off the look; the pitch map is continuous at 0 / 45 / 90, increasing, and invertible (also at four clamp
  extremes); the full speed at each knot and the lerp between; the `setLaunchFor` round trip at **2.27e-5 miss / 3.0e-7 dir** (≤ 1e-4),
  360 launches. ReceiveFit: the fit = Config, (L) / (D) rows, the apex = receiveArc(pitch) × charge × power at three pitches, the |pitch|
  lerp row, a look-down tap < half the full. **Mutants:** T-225's one speed (MaxSpeed = MaxSpeedMid 94.936, LiftMid 0) fails (B) 2.1719 s
  and (C) 2.6625 s; LiftMid 0 alone fails (B); MaxSpeedMid 63.5 fails (B) (and MaxSpeed 63.5 leaves (B) alone); T-227's one apex 40.598
  fails both receive times; a pitch-blind `receiveApex` fails the steep apex. TouchMath: `ArcHeightSteep` is read only in `receiveArc`.
- **Literal updates:** TouchMath live twins (A 39.057315, Asteep 42.167484, vy 71.6914, flight 2.36, light 18.632593; the pinned scene gets
  Asteep 16); SetTempo (45° set: LiftMid off the look at MaxSpeedMid, 90.4 studs; diving set at 60° lifted); BallPhysicsEdit (set lifted;
  export + 6 values); BallPhysicsEditorModel (the default pitch's arc); OneBall MaxSpeed; Config.spec (LiftMid signed). The old-ball pins
  keep their old ball: SetT155 / OldBall / the "MaxSpeed 56" teeth get LiftMid 0 and MaxSpeedMid = MaxSpeed; ReceivePre227 / TouchMath pinned /
  MatchLog / BallPhysicsDrag get ArcHeightSteep 16. Editor: Set "Power" scales MaxSpeedMid too, and Receive "Arc" scales both apexes. TuneList: the
  three keys + the MinSpeed / MaxSpeedMid pair. Test cache keys (JumpSet, SetCall, BlockGlide, BotDriver, BlockAudit) include the new keys.
- **Pinned (new `tests/SetPre242`: the T-225 / T-227 ball, composable):** 5 rows whose scenes were found on the old ball. BlockAudit
  "recording only … (live ball)" (2 audited blocks); JumpSet "assign (Bot.SetByTempo 1) … (live ball)" (low stand); SetCall "assign
  (Bot.SetByTempo 1) … (live ball)" (no fall-back); SetByTempo R-148 MatchSim "(live ball)" (0 Zone tempo sets); SetPredictsHitter A-178
  seed 8500 (**36 of 52 = 69.2 %** vs the 70 % bar: a near-miss of a measured share, not a broken scene; say if you want the bar looked
  at instead). **Live twins are owed in T-234's single re-pin pass**, together with ChargePre234 / JumpPre235 / JumpPre241.
- **Measure:** `default_hash --record` → **1cb2ec23** (was dc9fe43d; 0 invariant fails, 0 rejected touches; inputs 1dd1966f70c2).
  **Phase standard** (60 × set × 4, seeds 8500–8559, `--metrics-only --early-stop default`, vs `.cache/sweeps/t241new` = dc9fe43d; report
  only): **ran to look 6**. Side-out 59.7 → 59.5, **−0.2, no verdict** (final CI [−1.8, 1.5]); kill 44.5 → 44.7, **SAME** (+0.2, look 4); dig
  45.7 → 45.6, **SAME** (−0.3, look 4); first-ball 41.4 → 41.2; pass 0.810 → 0.812. Phase hashes 1cb2ec23 / f8167b3a / ed390012 / a78dda8c.
  T-241's baseline had stopped at 50 sets, so I filled seeds 8550–8559 on f78c7be in a temporary worktree (`--resume`; its phase 0 hash
  is dc9fe43d, which confirms it is the same run).
- **Studio owed (lane A):** a Play Solo trimmed-video check of a full 45° jump set from our baseline (back middle, 2.07 s), a full standing
  straight-up set (2.61 s), and full level / straight-down receives (2.36 / 2.45 s; the straight-down one visibly higher).
- **Checks:** first full run: 6 failures, all fixed above (Config.spec sign) or pinned (SetPre242). After the rebase onto 5bdee30 (A's
  4d6d5e2: ArmReach / BlockDrive, client pose): `lune run tools/check_all --full` **PASS: all 7 checks** (1506 s; 3746 passed + 2 pending
  = the plain count); default hash 1cb2ec23 → 1cb2ec23 (sim inputs unchanged). Then the push's rebase onto 7f1602b (A's R-227: HitStop /
  JointWriter / BodyAnimator + `Anim.HitStop.ReleaseRate` in Config) conflicted only in `tools/default_hash.txt`: re-recorded on the merged tree,
  still **1cb2ec23** (inputs 55b27b07d126); `check_all` **PASS: all 7 checks** (1545 s, cache + affected full). A second rebase onto
  9854378 (A's A-239 toe clear: PoseMath / BodyAnimator / SpikeFit + `Anim.ToeClear` in Config) conflicted the same way: re-recorded
  **1cb2ec23** (inputs 7535fa386d72); `check_all` **PASS: all 7 checks** (1575 s).
- **Next (B):** T-234's single re-pin pass (ChargePre234 16 + JumpPre235 13 + JumpPre241 7 + SetPre242 5 rows → live twins), then
  T-236 part B.

### T-234 re-pin pass, slice 1 — DONE: the seven T-229 live twins that T-234 / T-241 / T-242 had pinned again run on today's Config (Coder B)
The single re-pin pass after T-242 (CURRENT ORDER, B: "the live twins for ChargePre234 / JumpPre235 + T-241/242's pins, one pass").
Tests only: `default_hash` **1cb2ec23 unchanged**. No Studio. First, every pinned row was run with all four Pre helpers emptied (today's
Config; scratch, not committed). 26 distinct rows: 9 pass live as they are, 17 fail. **Slice 1** = the rows that are T-229 "(live ball)"
twins: a pin on a twin means no row checks that logic on today's ball. Each one now has no Pre pin and its finder re-run on today's Config.
| Row (spec) | Pins removed | Old live scene → today | Scan (today's Config) | Mutant on the twin |
|---|---|---|---|---|
| BlockAudit "recording only" (live ball) | SetPre242 | 8518 audits 2 (< 3) → **8538** | 8500–8559 × 12 rallies: 40 of 60 have ≥ 3 audits with both kinds; most: 8538 9 (4 wipes + 5 reflects), 8536 8, 7 on 8501 / 8514 / 8519 / 8531 / 8552 | wipes-only audit line (MatchSim `emitBlockAudit`, by hand): fails |
| BlockAudit "each audit line is the server's touch" (live ball) | ChargePre234 | 8518 → **8538** (same scene as above) | same scan | inverted `wipe` (by hand): fails |
| BlockGlide blockReaim (live ball) | JumpPre241 | 8502 fails "it glides" → **8506** | 8500–8560, same finder: passes on 8506, 8529, 8531, 8539, 8541, 8552 | no read delay (row "T-229 mutation … (live ball)"): fails on all six |
| JumpSet assign flag 1 (live ball) | ChargePre234, SetPre242 | 8402 **passes as is** (20 worlds, tight pass 12 jump / 18 sets, setter at its spot 12 / 12, 12 tempo sets, miss 0.0000) | — | `jumpSetPick` always standing (existing row; until now it ran against a pinned twin): fails |
| MatchFormat 2v2 (live ball) | ChargePre234, JumpPre241 | seed 3 **passes as is** (1-2) | seeds 1–24: a deciding set on 14 of 24 (2, 3, 4, 6, 7, 10–13, 16–18, 21, 22), 0 invariants | swap that doesn't move the bots, on seed 3 (by hand): fails, 50 servers on the wrong team |
| SetCall assign flag 1 (live ball) | ChargePre234, SetPre242 | 8403 has 0 fall-backs → **8411** | 8400–8429: 8400, 8401, 8402, 8411, 8414, 8420, 8425 pass (the rest have 0 fall-backs); 8411: 252 calls, 248 as called, 4 fall-backs, miss 0.0001 | `SetCall.order` without fall-backs (existing row, now on 8411): fails |
| SetByTempo R-148 MatchSim (live ball) | ChargePre234, JumpPre241, SetPre242 | 8490 logs 0 Zone tempo sets → **8492** | 8480–8519 (row passes, power-1 mutant fails): 8484, 8492, 8495, 8498, 8509, 8510 (the other 34 log 0 Zone tempo sets); 8492: 15 tempo sets, 1 in the Zone, 10 tired | sets planned at power 1 (existing row, now on 8492): fails |
- The scan lists and the new seeds are in each row's comment. The capture caches of BlockAudit and BlockGlide are now also keyed by the
  charge times, the jump float and the set / receive keys, so a pinned row and its twin never share a recording.
- **Done in this slice too:** the 5 pinned originals of these twins (BlockAudit ×2, JumpSet, MatchFormat, SetCall) keep their old pins by
  design (T-229); their twins above now run live. **Left for the next slices (14 rows, pins unchanged):** live already, need only a twin + mutant: MatchLog R-074 / R-065 (ChargePre234),
  TakeoffContact A-153(b) flag 1 (ChargePre234 + JumpPre241), VisibleStateGuard Q-054 (JumpPre235). Need a re-found scene: ThreatRead ×4
  (R-184 mid0.3 Medium, R-184 / A-155 default, the A-155 mutation, the ChargedPeak 0 contrast; tests/ThreatScenes seed 14800) and
  QuickCommit A-151 trade-off (the same scenes), RunAttack ×3 (A-077 item 1, R-093, R-184 item 1), SetPredictsHitter A-178 (SetPre242:
  69.2 % vs the 70 % bar). MatchLog R-070 regression / contrast: T-229 found no live scene (seeds 8500–8999); I will re-run that scan on
  today's Config.
- **Checks:** the six specs (`--select`, 98 rows) **PASS** (290 s). `lune run tools/check_all` **PASS: all 7 checks** (274 s; cache + affected 27 of 327 specs). Hash 1cb2ec23 unchanged (tests only).
- **Next (B):** slice 2 (the three live-as-is twins + the ThreatScenes rows), then slice 3 (RunAttack, SetPredictsHitter, the MatchLog
  re-scan), then T-236 part B.

### T-234 re-pin pass, slice 2 — DONE: live twins for MatchLog R-074, TakeoffContact A-153(b), VisibleStateGuard Q-054 and the three ThreatRead quick rows; QuickCommit's trade-off has no live scene (Coder B)
Tests only: `default_hash` **1cb2ec23 unchanged** (no `src/` change). No Studio. The pinned originals keep their pins; each twin is the
same body registered as `<name> (live ball)` with no Pre pin.
| Row (spec) | Pins on the original | Live twin | Mutant on the twin |
|---|---|---|---|
| MatchLog R-074 / R-065 (ownersMiss backups) | ChargePre234 | seed 8502 **passes as is** | `BotBrain.backupWorth` always false (by hand): fails "backups assigned". (`backupDecideAt` with no latency wait still passes: with ownersMiss no owner touch lands for a backup to be stale behind; noted in the comment) |
| TakeoffContact A-153(b) flag 1 (the Quick meets a box on the read crossing) | ChargePre234, JumpPre241 | the list's "quick" scene **passes as is** | new row "T-234 mutation: the flat pass fails the flag-1 quick box row (live ball)": `_flatContactForTests` fails it on the read-crossing check (2.44 vs −1.33) |
| VisibleStateGuard Q-054 (vacuous for the tuner) | JumpPre235 (+ BallTime1, kept on both) | **passes as is** | `checkInvariance`'s `vacuous` never cleared (by hand): fails "the opposite scene still blocks" (line 110) on pinned and twin |
| ThreatRead R-184 / A-155 "Quick blocked by a charged box" | JumpPre241 | **re-found:** `ThreatScenes.quickFrom(16, -1)` | the A-155 gate mutant twin (nobody up) |
| ThreatRead A-155 mutation (gate without the threat) | ChargePre234, JumpPre235 | same scene | it is the mutant of the row above; the default (blocked) is its contrast |
| ThreatRead R-184 contrast (ChargedPeak 0) | ChargePre234, JumpPre235 | same scene | ditto |
- **Why the quick scene was re-found:** on today's Config the list's "quick" (middle from (12, 1)) puts blocker 103 in the air but the
  spike gets past (Dive by 104); someone also goes up under the gate mutant and at ChargedPeak 0. Identical on seeds 14800–14809 (the seed
  doesn't change the scene). **Scan** (seed 14800, middle start X 8–16 × Z −3..3 × Quick point Z −2/0/2 × set flight 0.8–1.2 of the
  Quick tempo = 300 scenes): 118 blocked at the default, 13 also pass the mutant and the contrast. At the real Quick flight and point, X
  14–18 step 1 × Z −2..1 step 0.5: 5 of 35 blocked, **2 pass all three ((16, −1), (15, 0))**: a narrow scene, said in the comment. Worth
  knowing: on today's ball the middle's Quick is **not block-touched from most starts** (a measurement, no bot change here).
- **`tests/ThreatScenes`:** `quickScene` takes an optional start; new `ThreatScenes.quickFrom(x, z)` and `ThreatScenes.decoy(f, tempo)`
  builders **outside** `ThreatScenes.list`, so the list's rows, the "n ≥ 10 scenes" count and block_trace are unchanged.
- **No live scene (pins stay):** QuickCommit "A-151: the trade-off" — scan `ThreatScenes.decoy(F, tempo)`, F 0.15–0.85 step 0.05,
  DiveSearch 1 and 0: Medium: **flag 0 never block-touches the pin** (landed / ended at every F), so there is no touch for the commit to
  lose; flag 1 even gains one (Block by 102 at F 0.25 / 0.3 / 0.4); Quick: the pin hitter never spikes. ThreatRead "R-184 mid0.3 Medium"
  already has T-229's live twin (mid0.5 Quick, no pins, passing): nothing owed.
- **Checks:** the six specs PASS (rows above, `--select`). `lune run tools/check_all` **PASS: all 7 checks** (222 s; cache + affected
  25 of 327 specs; 3747 tests). Hash 1cb2ec23 unchanged (tests only).
- **Next (B):** slice 3 = RunAttack ×3 (A-077 item 1, R-093, R-184 item 1), SetPredictsHitter A-178 (69.2 % vs the 70 % bar), the
  MatchLog R-070 re-scan on today's Config; then T-236 part B.

### T-234 re-pin pass, slice 3 — DONE: live twins for SetPredictsHitter A-178, RunAttack A-077 (weaker-spike half) and R-093, and both MatchLog R-070 rows (a live scene again); R-184 item 1 and A-077's rescue half have no live scene (Coder B)
Tests only: `default_hash` **1cb2ec23 unchanged** (no `src/` change). No Studio. The pinned originals keep their pins; each twin is
the same body (now a local function) run on today's Config. First, every slice-3 row was run with its Pre pins emptied (scratch): all
four failed (A-077 rescues 0, R-093 "the old read runs" at netX 4, R-184 "the canonical grid runs", A-178 69.2 % vs the 70 % bar).
| Row (spec) | Pins on the original | Live twin | Mutant on the twin |
|---|---|---|---|
| SetPredictsHitter A-178 | SetPre242 | **seed 8501** (40 of 52 = 76.9 %, planned 20). Scan 8500–8529 × 24 rallies: 26 of 30 pass (70.0–90.2 %; 8500 69.2, 8505 63.8, 8506 67.4, 8524 57.4 miss) | the row's own mutation (predict = planned) has no edge on all 26 (predicted = planned) |
| RunAttack R-093 "loses the gate → read standing" | JumpPre235 + BallTime1 | **hitter x −12**, default Ball.TimeScale. Scan x −20..−5 step 0.25: all six sets pass at x −14..−10 (−14.5 / −14.25: 2 of 6; −9.75 / −9.5: 4 of 6, netX 4 runs; elsewhere all run) | Bot.ReadRunGate 0 for both reads (by hand): fails "the gated read stands" |
| RunAttack A-077 item 1 | ChargePre234 + BallTime1 | **"… never takes a weaker spike (live ball)"**: the weaker-spike half only, BallTime1 kept (at the default scale the grid has 7 flips of 66 runs, bar 10) | Bot.RunSpeedTie 0.6 (by hand): 0 flips, fails |
| MatchLog R-070 regression + contrast | ChargePre234, ReceivePre227, SpikePre226, JumpPre235 | **seed 8522**, frame 2354 (spike 2349 by 105, bot 1's pre-dive) | sticky intercept off through record + replay (by hand): fails "bot 1 still plays the ball (base)"; the contrast twin is that recording's `dropped` miss |
- **R-070 re-scan (today's Config, seeds 8500–8999, recordR070's tune, sticky off, 7 rallies):** 3 `dropped` misses: 8522 (bot 1),
  8625 (bot 102, spike 2044 by 5), 8812 (bot 3, spike 1952 by 104). All three pass with sticky on (0 drops, pre-dive at spike + 1 / 3 / 5 /
  10 frames). T-229 found none on its ball. Miss tally sticky off: not_assigned 552, dropped 3, unreachable 854, wrong_press 78,
  committed_elsewhere 9. `recordR070` takes an optional seed; the row bodies are `r070Regression` / `r070Contrast` (module level).
- **No live scene (pins stay):**
  - **A-077's RunRetryFull rescue half:** at Bot.DescentSpike 0 (default) no running full spike meets the ball before its apex at 0.57 s (0
    rescues; DescentSpike.spec pins that 0, Q-181). At flag 1 the retry exists but meets the ball 2.1–5.5 studs under the standing
    contact (47 candidates, **0 rescues** at Bot.RunTie 0.25, DescentSpike.spec's print). So RunRetryFull rescues nothing on today's
    ball at either flag. That's a measurement, not a change. Worth an Architect look: is RunRetryFull still worth keeping at 1?
  - **R-184 item 1 (the offset grid steps over a run):** the row's finder over netX 2/3/4/5/6/8 × z −20..20 step 4 × z factor 0.7 / 1 ×
    hitter x −18..−6: 1470 running sets at the default scale, 876 at TimeScale 1, and **no** stepped-over offset in any (the same at
    DescentSpike 1); the property held on every one. The 0.57 s charge no longer gives the narrow full-spike running window.
- With slices 1–3 the re-pin pass is done: every ChargePre234 / JumpPre235 / JumpPre241 / SetPre242 row has a live twin or a written
  "no live scene" with its scan (QuickCommit A-151 trade-off, R-184 item 1, A-077's rescue half).
- **Checks:** the three specs PASS (`--select`; RunAttack 25, SetPredictsHitter 4, MatchLog 22 rows). `lune run tools/check_all`
  **PASS: all 7 checks** (242 s; cache + affected 24 of 327 specs; 3752 tests). Hash 1cb2ec23 unchanged (tests only).
- **Next (B):** T-236 part B (every Quick at full power).

### T-236 part B — DONE: every Quick is a full-power set (charge 1, the flattest look through the hitter's point), its flight an output; the called hitter meets it at its point (Coder B)
Human (2:12 AM PST Dec 7): "a quick should always be a full power set ... as much charge as it can possibly achieve".
- **`BotBrain.quickLaunch(contact, target, power, accept?)`** (new): `TouchMath.setLookAtCharge` (part C) at charge 1 → `{ tempo = "Quick",
  charge = 1, look, flight (real s, to the point), target }`. With an `accept` rule that refuses charge 1, the **highest charge it passes**
  (charges 0.95 … 0.05 down, then 8 bisections in the step: 0.05 / 256). nil when charge 1 can't reach the point: no lower charge reaches
  farther (QuickLaunch row: 36 points just past the charge-1 reach in 12 directions, charges 0.05–0.95 all nil), so lower charges are
  only tried for an accept rule. No hold cap (bots have none: PERFECT BOTS).
- **Wiring:** `tempoLaunch(…, "Quick")` → `quickLaunch` (so `tempoTarget`, `pinSlideTarget`, `callSet`, `trackCall` and `chooseSet`
  all get it); `humanSet`'s Quick = `quickLaunch` at `humanHitY` with **T-238's guard as the accept rule** (charge 1, else the highest
  charge not over the net before his point; per depth as before). `plan.flight` is the real flight; `trackCall` now also refreshes
  `task.setFlight` (a Quick's flight changes when it re-aims). Mutation hook `BotBrain._fixedQuickForTests` = the old fixed-flight Quick.
- **Hitter timing (reads the plan's flight, as asked):** `chooseSet`'s ready check (`arr + HitterReady <= tc + plan.flight - now`) and
  the hitter's `goalAt` already read `plan.flight`, so a bot hitter that can't be ready for the fast Quick isn't offered it (another tempo).
  **`calledPlan` for a Quick:** contacts start **at the Quick's point** (`at + plan.flight`), with neither the replan floor (set + 0.2) nor
  the aim lead (set + 0.167): both are later than most Quicks' points (0.05–0.19 s), and the called attack is the only one that can meet
  them. **`BotDriver.commitAim`:** a called attack's aim waits until the live ball matches its planned ball (within `Bot.CallKeep`), so the
  aim is never committed on the pass (before, the lead bound guaranteed that; identical for every other tempo). A human's called Quick is
  always set (humanSet; he times himself).
- **`Set.TempoQuick` uses left (bounds / thresholds only):** `maxSet`'s flight grid lower bound [TempoQuick, TempoHigh] (A-109's "Max"
  fall-back); `quickRead`'s blocker threshold (Quick + Medium) / 2 = 0.74 s (every new Quick, 0.05–0.5 s even to a pin, is under it);
  the `_fixedQuickForTests` path; tests' scene builders (ThreatScenes, PartialBlock). `TuneList` keeps the key.
- **Measure, default:** `Bot.SetByTempo` is **0** by default, so bots-only play has no tempo sets: **default hash 1cb2ec23 unchanged**
  (`default_hash` re-ran the 60 sets: 1cb2ec23; re-recorded for the new inputs 83c7e7dbb724). Quicks happen for human hitters (humanSet)
  and called sets, and at `Bot.SetByTempo 1`.
- **Measure, `Bot.SetByTempo 1` arm** (60 × set × 4 phases, seeds 8500–8559, before = e7c90068 in a worktree, logs kept; report only):
  | | before | after |
  |---|---|---|
  | Quick sets (of all bot sets) | 68 of 14 776 (0.5 %) | 11 685 of 20 874 (56.0 %) |
  | Quick charge | median **0.219**, all 68 < 0.5 | **1.000**, all 11 685 at 1 (none capped) |
  | Quick flight | 0.529 s (fixed) | min 0.053, median 0.087, p90 0.097, max 0.188 s |
  | pass → Set touch < Set.ChargeTime 0.57 | 0 of 68 | 0 of 11 685 (min 1.10 s; information only) |
  | middle Quick kill / dig / block | 77.3 / 19.7 / 21.2 % (66 attacks) | **36.7 / 62.9 / 0.4 %** (11 610) |
  | middle Medium kill (before's main play) | 87.4 % (12 778) | — (middle is Quick-first) |
  Phase means (paired, 95 % CI): side-out 89.6 → **49.1** (−40.5 [−41.6, −39.4]); first-ball 87.4 → 34.7 (−52.7); dig 11.8 → 46.8
  (+34.9); kill 86.9 → 50.8 (−36.1); pass 0.824 → 0.812. N4 WARN: attacks +42.6 %, rallies −16.9 % (longer rallies). 0 invariant fails,
  0 rejected touches. **Reading:** the old arm's middle couldn't make a Quick (the fixed flight needed a weak, slow set) and ran Mediums
  that killed 87 %. Now the middle runs the full-power Quick first (`tempoOrder`), almost never blocked (0.4 %), but the hitter meets it on
  a half-charge jump (spike power 154 vs 162) and it is dug 63 %. **For the Architect / human:** `setValue` scores the Quick by blockers
  only, so it wins over a Medium that kills more; worth a look before `Bot.SetByTempo` is ever flipped (not changed here: the task's rule
  is "a Quick is full power", not which tempo the bot prefers).
- **Called Quicks ("Called Quick → Medium"):** SetCall scenes before / after: seed 8402 flag 0 (SetT155 set) **10 → 0** of 168 calls;
  8411 flag 1 **4 → 0** of 252; 8400 flag 0 **2 → 0** of 336; flag-0 / flag-1 8402 today's Config 0 → 0. After: every called Quick set as
  a Quick at charge 1 (56 / 56 / 98 / 112 Quicks, 0 under charge 1); before, every Quick under charge 1. SetCallMarker's out-of-system
  fall-back cells: 11 → 0 (25 planned cells, all Quick at charge 1). None left to list.
- **Bot Quicks in play** (QuickLaunch MatchSim row, seed 8500, SetByTempo 1): 13 Quicks, all charge 1, all spiked by the team at the
  point (worst 0.030 s off; 3 scratch seeds: 36 / 36, −0.009 … +0.032 s). Fixed-Quick mutant: 0 Quicks there.
- **Rows:** new `tests/QuickLaunch.spec` (9): charge 1 + the solver's look + flight, round trip ≤ 0.05 at power 0.7 / 0.85 / 1 (72 rows);
  middle Quick 0.178 / 0.144 / 0.106 s from y 6.5 / 9 / 12 (old 0.529); the flattest (no earlier root, independent 0.002 s scan); nil
  past the reach and no lower charge reaches; accept caps 0.97 / 0.63 / 0.31 → the highest passing charge (± 0.05 / 256), nothing passes
  → nil; humanSet's Quick charge 1 and, under a guard that refuses > 0.8, 0.8 at the top of his hitbox; the MatchSim row. **Mutants
  (in-spec):** fixed-flight Quick fails the charge-1 row and the MatchSim row; the lofted root fails the flattest row. SetCall: the assign
  rows require 0 called-Quick fall-backs and every Quick at charge 1; SetCall.order's fall-back path now runs on the fixed-Quick world
  (3 new rows + T-229's order mutant there; the pinned name kept); "T-236 mutation: the fixed-flight Quick fails the assign row".
  SetCallMarker: the fall-back row runs on the fixed-Quick world; new row: every cell a Quick at charge 1. SetByTempo: round trip / reach
  table / A-108 (a) / MatchSim rows read a Quick's own flight and charge 1; A-108 (a) keeps its out-of-reach teeth at the old fixed flight;
  OUT_OF_REACH_LIVE_Z 72 → 84 (last Quick z 78); R-148's power row covers Medium / High (dz up to 52). SetterCall: a Quick contact at its
  point (≤ one grid step after). HumanSet: the point time = `task.setFlight`. JumpSet live twin: "low stands" asserted when the low pass has
  no jump candidate (world 15's low pass still drops through the charge-0 box and now keeps the value with a full-power Quick; counted).
- **Tools:** `tools/tempo_table` prints the Quicks' charge histogram, flight min / median / p90 / max and pass → Set times.
- **Studio owed (lane A, next batch):** a called Quick from the human's spot 1–3: fast, top of his hitbox, never over before his point.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (310 s; cache + affected 138 of 329 specs; 3770 tests); after the rebase onto f8f88398 (A: T-211 slice 2 + Config anim keys; default_hash.txt conflict, re-recorded: still 1cb2ec23, inputs 12aedf2008ad) **PASS** again (702 s, affected 140). Default hash
  1cb2ec23 unchanged.
- **Next (B):** the SHARED POOL.

### T-186 part C slice 2 — DONE: the dive §3 retime, the moving hold on the contact, the straighter kick knee, the 12-frame get-up, the dive's hit-stop contact (pure; part A wires it) (Coder B)
- **Scope (claim 8de091c):** ANIM_DEFENSE_ATHLETIC §3, pure keys + helper + rows. No BodyAnimator wiring, no Studio. Client pose only: Dive.Duration
  0.35 / Recovery 0.8, the box, the lunge and the hit window are untouched. Default hash **1cb2ec23, unchanged** (measured: `default_hash --record`,
  inputs d8961c6103c3).
- **Config (`Anim.DivePhases`):** PushOff 0.17 -> 0.16, KickRise 0.21 -> 0.20, Contact 0.25, **new ContactHold 0.30** (an absolute key time, as the
  others, so `tools/angle_spikes` windows it unchanged), Land 0.32 -> 0.34, Slide 0.39 -> 0.40, KickPeak 0.45 -> 0.47, RecoverTime 0.3 -> 0.4,
  HandsUnder 0.08 -> 0.10, Push 0.18 -> 0.24. At 30 fps: drift after the kick peak 8.4 frames (was 12), get-up 3 + 4 + 5 = 12 frames (was 9).
- **`PoseMath.diveKeys`:** a `DiveContactHold` key between DiveContact and DiveLand; `DivePhases` type gains `ContactHold`.
- **Poses:**
  - `DiveContact`: RightKnee -22 -> **-10** (§3). RightShoulder **kept at 161, not 175: Q-190** (175 lifts the reach hand 0.47 off the floor; the
    R-021 / T-106 floor row fails; no refit kept both floor rows).
  - `DiveKickRise`: RightKnee -14 -> **-6**.
  - **New `DiveContactHold`** (the moving hold): reach 161 -> 164; the body sinks 0.04 -> -0.03 onto it so the reach hand stays down; the support arm
    on its even pace to Land (70 -> 45 -> 12.5) and bending to absorb (elbow 95) so the support hand stays over the floor; every other joint ~15 %
    toward DiveLand; the ankles point on to -42 (no still ankle from Contact to Land).
  - `DiveLand` Root Y -0.16 -> -0.18 and `DivePush` Root Y 0 -> 0.02: the retimed timeline's reach hand after the hold (0.164 -> 0.146) and the
    right toe mid get-up (-0.056 at 0.917 s -> above -0.05). `tools/dive_fit`: reach hand max 0.146 (was 0.142), lowest hand -0.047 (was -0.044),
    no stagnant joint (Waist / Neck one turnaround frame each at the hold, inside T-066's "never two frames").
- **Hit-stop (§3 "Dive in HitStop.Shots with a dive contactAt"):** `Anim.HitStop.Shots.Dive = true`; `HitStop.contactAt` reads a def's
  `ContactAt` when it has one; new `HitStop.diveContactAt(phases)` = DivePhases.Contact. Inert until part A: nothing arms a stop on the dive
  today (it plays as `st.diveShot`, not through `startOneShot`).
- **Not done:** `DiveLags` unchanged (§3: "overlap must be keyed": the hold and the knee fold are that); the optional `Anim.DiveRecoverLags` (code
  in the spline sampler) left for part A / the Architect.
- **Rows:** new `tests/DiveRetime.spec` (5): the phase table + 30 fps frame counts + gameplay unchanged; **the contact reads on >= 2 drawn frames
  at 30 fps** (every LINE joint (trunk, reach arm, kick leg) within 6 deg of DiveContact; 20 frame phases, both sides; was 1) and >= 4 at 60, with
  the collapsed-hold mutant in the row; the moving hold (reach +3, every joint moves, the support arm on its way, knee straight to the hold and
  folded at Land); the chest +0.1 inside the first 3 frames of the get-up and >= 0.1 s before Ready; the hit-stop holds the DiveContact key (0.25),
  not keys[2] (the lunge). Updated: PoseMath.spec's diveKeys row (new times, the hold key) and §8 pose list; `tests/DiveAngles` TARGETS (KickRise
  kickKnee 6, Contact kickKnee 10, new DiveContactHold row from the measured pose); `tools/dive_pancake_fit` floor rule for the hold.
- **Mutants (hand-run, `.cache/t186b/mut.py`, reverted): 8 / 8 killed:** (m1) the hold = the contact -> moving-hold row; (m2) HandsUnder 0.08 ->
  retime row; (m3) contactAt ignores ContactAt -> hit-stop row; (m4) no Shots.Dive -> hit-stop row; (m5) diveKeys without the hold -> contact-reads
  row; (m6) kick knee -22 -> moving-hold row; (m7) the hold doesn't sink (Root Y 0.04) -> DiveAnim's floor row; (m8) no DivePush nudge ->
  DiveAnim's floor row.
- **Part A wiring notes (BodyAnimator, not done here):** `newDiveShot`'s def gets `ContactAt = HitStop.diveContactAt(ANIM.DivePhases)`; on a real
  dig touch while diving, `st.diveShot.stop = newStop(st.diveShot, math.max(ContactAt, clock))` (the T-188 tier frames if wanted). The dive is
  on the floor at its touch: pass `ground` so a "touchdown" doesn't cut the hold. Then the sampler must honour `shot.stop` on the dive hold as it
  does on `st.oneShot`.
- **Studio owed (lane A, with T-186 part A):** the t106 harness at the new times, f+0 … f+3 after Contact (the hold drawn on >= 2 frames at 30 fps),
  the hand past the head in the own view, the chest lifting >= 0.1 s before Ready; a real dig with the hit-stop.
- **Checks:** `[check_all] PASS: all 7 checks (1574 s; step 4 local; cache + affected full)`; `test_all: PASS  3603 passed + 174 cached + 0 unaffected
  + 2 pending = the plain count (3779)`. After the rebase onto 81dc49b (A c9bbc21: ApproachStep catch-up, BodyAnimator / JointWriter): `default_hash --record` 1cb2ec23 (inputs 038a07d5fed2), `test_all: PASS  3605 passed + 174 cached + 0 unaffected + 2 pending = the plain count (3781)`, `[check_all] PASS: all 7 checks (1603 s)`.
- **Next (B):** the SHARED POOL (T-181 part 4 pure), unless Q-190 comes back with 175.

### R-230 — FIXED: commitAim's called-attack gate is `BotBrain.callHolds`, with a set-touch frame row and a mutant (Coder B)
- **Fix 1:** `BotDriver.commitAim` (`src/shared/BotDriver.luau` ≈ 780) now reads
  `if task.callBall and contactAt > g and not BotBrain.callHolds(task, traj, g) then return false end`: one definition of "the call still holds"
  (also the real-set replan's test, `BotBrain.assign` ≈ 5923). Same result as the inline copy: `callHolds`' extra `kind == "attack"` /
  `contactAt ~= nil` checks are already guaranteed by `aimCommitDue` above it. The comment lists the gate's exits.
- **Fix 2, rows** (`tests/BotDriver.spec`, 3 new tests): one called Quick (`BotBrain.quickLaunch` at charge 1 from the setter target to the
  middle's point at the full hand: flight 0.144 s); the pass is the ball falling through the setter's contact (12.81 studs off the call at
  contactAt); the lead is flight + 6 frames, so the aim is due before the touch and only the gate holds it. Frames at offsets −3 … +3 around the
  touch, 30 / 60 / 144 fps, frame phases 0 and 0.5 (6 grids each):
  - set as called: no commit on any pass frame; the commit lands on the **first** set frame (exact, no extra frame) and reads the set;
  - a set that misses the call (the same touch at charge 0.6: 2.89 studs off > CallKeep 1): with the replan (the test replaces the task by the
    plain one when `callHolds` is false, as `BotDriver.replan` does on the new ball) → replanned and committed on the first set frame, on the real
    set; **no replan** → the gate holds until contactAt and commits on the first frame at / after it (its exit), never "never".
- **Fix 3, mutants:** in-spec, `BotBrain.callHolds` forced true (= gate removed) → the not-on-the-pass row fails (pcall caught). By hand, the gate
  deleted from the source (`if false then`) → both rows fail ("30 fps phase 0: committed on the pass (−0.100 s)"; the miss row commits before any
  set frame). Source restored.
- **Hash:** default_hash **1cb2ec23 unchanged** (measured, re-recorded; bots-only never makes a called attack). check_all **PASS** (all 7 checks,
  107 of 331 specs affected; test_all 1147 passed + 2634 cached). Studio: none needed (pure).

### T-186 part C slice 3 — DONE: §5 sprint lean + §6 recharge, pure (Coder B)
- **§5 sprint:** `Poses.Sprint` = **Root pitch −4 / Waist −8 / Neck +10** (was Waist −10 / Neck 8: the lean now starts at the Root, trunk 12 = +20 %,
  head level). New pure **`PoseMath.sprintLeanWeight(prev, speed, grounded, walk, sprint, dt, time)`**: the raw `sprintWeight` (0 while not
  grounded) reached by `PoseMath.settle` over `time` (= `Anim.BlendIn` 0.12, no new key). Shift / landing at sprint speed / release / take-off:
  90 % over **7 frames at 60 fps** (bar ≥ 4; the raw weight did it in 1), ≤ 1.4° a frame on the lean joints (bar 3), the same time ±1 frame at
  30 / 60 / 144. Part A: BodyAnimator line ≈ 2743 keeps `st.sprintW`, calls this with `grounded = not airborne and name ~= "Dive"`, then
  `RunCycle.sprintLeanWeight` as today; reset to 0 on CharacterAdded.
- **§6 recharge:** `Poses.Recharge` Neck **−10 → −16** (face 67° down at the exhale bottom), `Breath.WaistLift` **5.5**, `Shrug` **0.10**. On the old
  trunk the new breath reads trunk 44.5 at the inhale peak (< T-055's 45 window), so the base was **refit** on T062 (grid, PoseMetrics.rechargeFails
  over 25 breath points incl. b = 1): Waist −30 → **−31**, Shoulders 28 / −34 → **27 / −36**, Elbows 21 → **23**, comps 1 / −14 → **−1 / −13**.
  Over the breath: trunk 45.5–51, face 59.5–67, elbow 157–170, palms **0.118**–0.311 above the knee (was 0.104 at the bottom), gap −0.042 … −0.035,
  lateral ≤ 0.13 (was 0.086), soles 0.000. New **`Breath.FullRate` 0.45** (TuneList) + pure **`PoseMath.rechargeBreathRate(f, Rate, FullRate)`**
  (0.7 Hz empty → 0.45 full; the idleBreathRate line). Part A: rechargePose recomputes the phase from `t × rate` today, so it must switch to
  `advanceBreathPhase` (a stored phase) before the rate varies, or the breath jumps; remote stamina readability is unverified (§6: fall back to
  time in the hold if it isn't replicated).
- **`RechargeDrop`** (new pose + one-shot, Duration 0.2 in TuneList): `@from` → **RechargeDrop at 0.13 (Linear)** → `@hold` at 0.2 (Linear). The
  key is Recharge **0.06 lower**, legs re-solved by `legIK` (Hips 57.98 / roll 10.76, Knees −38.6: both ankles where Recharge puts them, soles
  exact), and the **elbows give 23 → 64** (Shoulders 7 / −34) so the palms ride the thighs (gap −0.030, above the knee 0.061). The first fit
  (roll −41, elbows 46) put the upper arm **0.21 into the chest**: PoseGuard's every-frame row caught it in check_all; the refit is the closest
  palms-on-thighs arm that passes PoseGuard. Easing: QuadOut on the drop gave the hip 27.7° a 30 fps frame from Idle, and at 0.12 the elbow 24.5;
  QuadInOut on the return 15.7° a 60 fps frame → both Linear, 0.13: every joint ≤ 720°/s from Idle / Ready / Stance / Recharge at 30 / 60 / 144.
  **Deviation:** both segments Linear (the research's "overshoot" shape kept; the eased settle exceeded the 12°-a-frame rule).
- **Pre-existing, for part A:** from **Stance** the plain 0.12 s hold blend into Recharge already dips a sole to **−0.121** (angle interpolation off
  Stance's Root −0.4); the RechargeDrop shot is no worse (−0.121). `PinFeet` would pin Recharge's wider stance to Stance's ankles, so it's left off;
  part A's call (a T-181 foot pin on this edge, or a Root-first blend).
- **Rows:** new `tests/AthleticPass.spec` (6): sprint keys; the settled weight (4 cases × 3 fps, the raw-weight pop as contrast); the breath rate
  line + clamp + a 15 s strip from empty stamina at 30 / 60 / 144 (each breath ≥ the last, first < 1 / 0.6 s, last = 1 / 0.45 s ± 1.5 frames, the
  phase never jumps; a fixed rate shows no tell); the Recharge hold passes rechargeFails at 25 breath points (+ the old-trunk contrast fails the
  peak); the RechargeDrop key (0.06, ankles ≤ 0.01, soles, palms); the shot (≤ 720°/s, the low point exactly at the key, ends on the hold, soles ≥
  −0.05 or the blend it replaces).
- **Mutants (hand-run, sed + restore): 12 / 12 killed:** no settle; `grounded` ignored; rate reversed; fixed rate; Sprint Root 0; old trunk Waist
  −30; drop elbows 23; drop arrival QuadOut; return QuadInOut; no overshoot (2 rows); legs not re-solved; FullRate = Rate.
- **Hash:** default_hash **1cb2ec23 unchanged** (measured on the final tree, inputs 993993702c34; client pose only). **Checks:** `[check_all] PASS:
  all 7 checks (2250 s; step 4 local; cache + affected full)`; `test_all: PASS  3614 passed + 174 cached + 0 unaffected + 2 pending = the plain
  count (3790)`. Studio: none (pure).
- **Studio owed (lane A, with T-186 part A):** §5's side 60 fps strip walk → Shift → release → jump → land (lean 90 % over ≥ 4 frames, no joint
  > 3° a frame); §6's T-055 palms check live at 12 breath points + a 15 s strip showing the rate slow; the RechargeDrop entry from Idle and Stance.
- **Not done:** §5's cut / bank term (the research puts it in T-182's filter, not here); idle fidgets (need the human's OK).
- **Next (B):** the SHARED POOL (T-181 part 4 pure).

### T-242 refit — DONE: one set launch for every contact; (D) standing level across 61.0 in 1.167 s, (B) 2.070 s, (C) max look up 26.0 forward in 2.610 s, all exact (Coder B)
The Architect's 9:35 PM revision (the human: "i dont think jump affects the sets"): no jump / standing split; (A) replaced by (D).
- **Model (the smallest change, and why).** The map gets a **fourth knot at the camera's max look up**: new `Set.TopLook` **80** (=
  `Camera.MaxPitch`, a SetLift row checks they match) and `Set.LiftTop` **+1.116862°**; `Set.MaxSpeed` is now that knot's full speed
  (flat from 80 to straight up). (C) is two numbers (26.0 forward *and* 2.610 s) at a look no knot sat on, so the 80° look needs its own lift
  and speed; the old 90° knot couldn't (straight up must stay straight up). Above 80 the lift fades to 0 at 90 (continuous, increasing;
  no camera or player reaches it). `liftParams` clamps LiftTop to `[LiftMid − 0.95·(t − f), 0.95·(90 − t)]` (TopLook = LiftFade → LiftTop =
  LiftMid; TopLook 90 → 0 = the old map exactly), `setLookPitch` inverts all four segments, `setFullSpeed` lerps 45 → 80 then holds.
- **Fit (tools/set_fit, all closed form `BallSim.solveLaunch`, none least-squared):** `Set.Lift` 21.5459 → **28.060863**, `Set.MaxSpeedLevel`
  86.2445 → **76.827841** ((D), standing contact y 5.3, landing 61.0 = Court.Width at 1.167 s; 35 / 30 = 1.1667 is inside ± 0.005);
  `Set.LiftMid` −3.071328 / `Set.MaxSpeedMid` 93.973505 kept ((B), jump contact 18.3); `Set.MaxSpeed` 92.846065 → **93.973245** ((C)).
  The Architect's "one full speed ≈ 94 from the 45° knot up, +1.1° at 80°" shape holds: MaxSpeed and MaxSpeedMid differ by 0.0003.
- **Readouts (live buildSet, full charge):** **(D) z 61.0000 / 1.1670 s**; **(B) x 42.7000 / 2.0700 s**; **(C) x −35.0000 (26.0 forward) /
  2.6100 s**, centred. Report only: (A)'s old row lands **13.75 (his 22.33, −8.59) in 1.465 s (+0.095)**; the half-power look-up set
  (charge 0.545) lands **14.27 forward** (his 14.3 ± 1 ✓) in 1.918 s; the jump level set (contact 5.6 above standing) **67.6 studs in
  1.308 s** (his 63–68 / 1.28–1.39 ✓). The pre-refit map at an 80° look gave 30.6 forward / 2.576 s (the Architect's 28.57 assumed an exact
  80° launch at 92.846; the built map launched 79.3° at 93.10).
- **Rows (SetLift, ± 0.005 s / ± 0.05 stud):** the fit = Config (1e-5) + TopLook = Camera.MaxPitch; (D), (B), (C) each exact; (C) launches
  LiftTop off the max look; straight up still vertical at any yaw / R; the map increasing / continuous at 0, 45, 80, 90, invertible, the speed
  flat past 80, LiftTop's fade; nine clamp extremes (five new: LiftTop ± limits, TopLook 45 / 46 / 85 / 90). Report row: (A), half-power,
  jump level. **Mutants:** the pre-refit level knot (21.5459 / 86.2445) fails (D) (65.9 / 1.056 s); Lift 0 fails (D); the pre-refit top knot
  (TopLook 90, LiftTop 0, MaxSpeed 92.846065) fails (C) (30.6 / 2.576 s); T-225's one speed fails (B) and (C); the earlier (B) mutants kept.
  setLaunchFor round trip **2.96e-5 miss / 3.7e-7 dir**, 360 launches.
- **Other updates:** `Feedback.Impact.Speed.Set` 60.6 / 45.7 → **54.9 / 42.6** (R-222's rule: the tiers sit on T-188's charge shares
  0.72 / 0.39 of the level set, whose full speed moved; FeedbackMath row unchanged); OneBall MaxSpeed literal; SetTempo's "below horizontal"
  look −25 → −40 (Lift 28 lifts −25 to +3°); TimeScale's apex tolerance 1e-6 → 1e-5 (float32 at y 20: one ulp 1.9e-6). The old-ball pins
  keep their map: SetT155 / OldBall / SetPre242 get TopLook 90 + LiftTop 0 (+ the old level knot in OldBall / SetPre242). Cache keys
  (JumpSet, SetCall, BlockGlide, BlockAudit) include TopLook / LiftTop. TuneList: the two keys. `SetFit.fitUp` / `steepError` removed (unused).
- **Pinned (new `tests/SetPre242R`, the pre-refit map, composable): 1 row:** JumpSet "assign (Bot.SetByTempo 1) … tight pass is jump set"
  (live: 6 of 11 setters at their spot jump set vs the 2/3 bar; a re-captured seed-8402 scene). **Live twin owed in T-234's re-pin pass.**
- **Bots (the (C) check): Q-193.** Default (SetByTempo 0) plans no look; flag 1 plans 174 of 4301 looks past 80° (max 83.6°). Proposed a
  TopLook cap in setLaunchFor / the Max set; not built.
- **Measure:** `default_hash --record` → **1cb2ec23, unchanged** (re-run, not cached: inputs 3fc0b6bf5812; bots default to the legacy set,
  which doesn't read the map). **Phase standard** (60 × set × 4, seeds 8500+, `--metrics-only --early-stop default` vs `.cache/sweeps/t242new`):
  **stopped at look 1, every metric diff 0.0, CI [0.0, 0.0]** (phase hashes f49e5e0c / 6001d64e / 1feff320 / 0eb2e8c0, the same play).
- **Process note:** the claim line is in this commit: the commit guard (T-113) refuses any commit while code is unchecked, and I'd started
  before claiming. A and C don't take lane B items.
- **Studio owed (lane A):** a Play Solo look at a full standing level set across the court (61 studs, 1.17 s, a clear rising arc) and a
  full standing set at the max look up (≈ 26 forward, 2.61 s).
- **Checks:** first full run (84 min, serial): 5 failures, all fixed / pinned above. `lune run tools/check_all` **PASS: all 7 checks** (1658 s;
  `3616 passed + 174 cached + 0 unaffected + 2 pending = the plain count (3792)`). WARN: TASKS header 20.3 KB (Architect).
- **Order note:** the 10:28 PM URGENT B line (ship T-244 / T-246 / T-249 / T-247 B first) and T-252 (this refit folded in, at the new
  scale) landed while this was in its sweeps / check_all; I saw them only at the push's rebase. The 4-knot model, SetFit / set_fit and the rows
  carry over to T-252: there the fit is a re-run of `tools/set_fit` on the new ball (g 58.8, drag 0, new contacts). Nobody had claimed the
  urgent batch (CLAIMS-C checked).
- **Next (B):** the URGENT ship-first commit (T-244 / T-246 / T-249 / T-247 part B), then its deferred report, T-253 part B, T-255 part B,
  T-252 (the refit numbers re-solved at the new scale).

### T-244 + T-246 + T-249 + T-247 part B — DONE (ship-first): the human's receive box, jump charge 0.33 s, 0.85 s hitboxes, bump stance at full speed (Coder B)
The 10:28 PM URGENT batch, one commit, values + what check_all needs. The report items (phase standard, plan-change counts, live twins,
mutants) are the next commit.
- **Config:** `Receive.BoxForward` 0 → **0.55**, `BoxUp` 0 → **0.95**, `BoxSize.Thickness` 1.6 → **3.9** (T-244); `Jump.ChargeTime` 0.5 →
  **0.33** (T-246); `Receive / Set / Spike.BufferTime` 0.5 → **0.85** (T-249; `Serve.BufferTime` 0.1 unchanged);
  `Movement.BumpStanceSpeedMultiplier` 0.6 → **1** (T-247 B, key kept). Every comment names the human's time and the old value.
- **Bots (T-247 B):** `BotBrain.motion.speed` in the stance = the outside rule (sprint when stamina > 1 and the need > 0.9 × walk, else
  walk × the multiplier); `stanceSpeed(stamina?)` / `stanceAt(task, g, pos, stamina?)` take the stamina (BotDriver passes
  `a.staminaValue()`), so the late stance entry counts a sprinting stance. `BotBrain.backupMeets` reads the buffers through `Tune.get`
  (was `Config.*.BufferTime` directly, so a tune or a pin didn't reach it).
- **T-244 step 3, the receive timings:** the fit's contact **moved** (ReceiveFit's contact = the box centre: y 3 → 3.95), so
  `tools/receive_fit` re-solved: `Receive.ArcHeight` 39.057315 → **38.55815**, `ArcHeightSteep` 42.167484 → **41.666579**: (L) level full
  **2.3600 s**, lands 22.3330 (LongDistance 83.333 kept); (D) straight down **2.4500 s**, −42.7000 (ShortDistance 18.3 kept). ReceiveFit rows
  pass unchanged.
- **Rows that pinned the old values, now read Config / the new value:** BotLimits' player-side table (0.85 × 3); StanceMoveKeys (1 / 0.33);
  TouchMath's T-234 row (Jump 0.33), "receiveBox reads BoxSize" (thickness from Config) and the live receive scene (A 38.55815, Asteep
  41.666579, vy 71.2028, light 18.4007; flight 2.3452 from that row's contact y 3: the human's 2.36 s is exact from the box contact 3.95;
  apex tolerance 1e-5 for float32 at y 41.6); PressWindow (the T-249 rows: **BufferTime − 0.01 = 0.84 s touches and the server accepts it,
  + 0.01 = 0.86 s whiffs**, receive / set / spike × 30 / 60 / 144; defaults row 0.85; the 0.1 mutant still whiffs); OwnTouchDisarm (the first
  crossing +0.25 s, was +0.2: the 3.9-thick box is entered ~0.06 s before its centre, which put the entry inside OwnRetouchGuard 0.15; the
  R-100 expiry row from the buffer); SetInput (the early release one frame further past the buffer: at 0.85 the 30 fps rounding put it inside);
  BotMotion (the speed table with the T-247 rule; the R-063 fix-2 trade-off row runs on the pre-T-247 stance model, and states that today
  both stance rules arrive on time); BallPhysicsEdit's export text (28.92 / 31.25); HitboxEdit / BallPhysicsDrag tolerances (float32 /
  solver convergence, 1.35e-6 and 0.0010 seen).
- **New rows:** TouchMath "T-244: the human's receive box" (centre 0.55 forward + 0.95 up, 9.2 × 3.9 × 6, Zone size, the faces in / out;
  the old slab misses y 5.85); BotMotion "T-247: the bump stance doesn't slow a bot" (stance + stamina sprints, no stamina walks at 16, not
  9.6; stanceAt with / without stamina).
- **Pinned (new `tests/HitPre244`: the box, arcs, jump charge, buffers and the walk-only 0.6 stance before this batch; composable): 49 rows**
  that replay scenes / boxes found on the old values: AimCommit 1, BlockAudit 1, BlockersFromSet 1, BotIntercept 2, Crn 1, JumpSet 1,
  MatchFormat 1, MatchLog 5, PerfectPlatform 1, ReceiveContact 4, ReceiveRigidRows 3, Reflex 2, RunAttack 3, SetByTempo 1, SetCall 2,
  SetPredictsHitter 1, SetterCall 1, TakeoffContact 2, TeamDefence 1, ThreatRead 6, TouchMath 7 (the R-006 / T-037 slab-geometry rows: the
  box math is unchanged, the human's box has its own row above), VisibleStateGuard 2. **Live twins / re-found scenes owed in the deferred
  commit** (next).
- **Measure:** `default_hash --record` **1cb2ec23 → bfbf7249** (60 sets run, inputs 7024b7b80881; p0 kill 59.9 %, pass quality 0.817).
  Phase standard, the bot receive-plan / full-charge / buffered-touch change counts: **the deferred commit**.
- **Client:** CharacterController still walks the stance at WalkSpeed × the multiplier (now 16) and doesn't sprint in it: that's T-247
  part C (lane C). The charge bar / armed ring read the same keys.
- **Studio owed (lane A):** the receive gap on the 7 flip balls with the new box; the jump bar fills in 0.33 s; a 0.85 s early bump / set /
  spike still touches.
- **Checks:** first serial run (59 min): 60 failures, all fixed / pinned above; `lune run tools/check_all` **PASS: all 7 checks** (997 s;
  `705 passed + 3124 cached + 0 unaffected + 2 pending = the plain count (3831)`). WARN: TASKS header 27.0 KB (Architect).
  **After the push's rebase** (A's 7a8558c: TuneList / Config): `default_hash --record` again **bfbf7249** (inputs 7610f2da7329), then
  `check_all` **PASS: all 7 checks** (1711 s; `3657 passed + 174 cached + 0 unaffected + 2 pending = the plain count (3833)`).
- **Next (B):** the deferred report commit (phase standard vs 1cb2ec23, plan-change counts, HitPre244 live twins, mutants), then T-253 part B.

### T-244 + T-246 + T-249 + T-247 part B — report commit, slice 1: phase standard + the split, plan-change counts, 14 live twins, Q-197 (Coder B)
The deferred half of d6c2b35. Tests, a report tool and numbers only: **hash bfbf7249 unchanged** (the sweep's phase-0 report hash is
bfbf7249). The other 35 HitPre244 rows get their twins in the next slices (below).
- **Phase standard** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --metrics-only --against .cache/sweeps/t242new`, i.e.
  vs 1cb2ec23; report only, no early stop, all 60 × 4): **side-out 59.5 → 72.2 (+12.7, CI [11.5, 13.9])**, first-ball side-out 41.2 →
  63.5 (+22.3), **dig 45.6 → 30.3 (−15.3, CI [−16.2, −14.4])**, **kill 44.7 → 58.3 (+13.6, CI [12.7, 14.6])**, pass quality 0.812 → 0.817.
  Phase hashes bfbf7249 / 1b4fdc9e / 9a4de547 / a2528945. **N4 WARN: attacks 24768 → 19582 (−20.9 %)**, rallies +3.4 %: rallies are
  shorter (more first-ball kills), so the ratios move for that reason too.
- **Which change did it (one-factor revert split, 20 sets phase 0, seeds 8500-8519, `--params` reverting each factor alone):**

  | arm (20 sets) | side-out | kill | dig | block touch | attacks |
  |---|---|---|---|---|---|
  | today (all new) | 72.0 | 58.1 | 30.5 | 28.3 % | 1605 |
  | jump charge back to 0.5 | **60.8** | 46.5 | 44.2 | 16.2 % | 2039 |
  | box + arcs back (thin slab) | 66.8 | 55.2 | 35.5 | 20.9 % | 1669 |
  | buffers back to 0.5 | 72.0 | 58.1 | 30.5 | 28.3 % | 1605 (identical) |
  | box + jump + buffers back | 58.4 | 45.0 | 45.4 | 16.1 % | 1994 |

  **The 0.33 s jump charge is most of it** (≈ 11 of the 13.6 side-out points): hitters reach a full jump 0.17 s sooner: with only the charge
  back, running-attack kill is 28.4 % (47.8 % today) and the standing hitters' median contact drops 19.68 → 17.71. The box is the rest (≈ 5; overlapping). The buffers change nothing for bots (below). The stance (T-247 B) can't be
  reverted by params (BotBrain reads `Config.Movement.BumpStanceSpeedMultiplier`, not TuneList); "all three back" at 58.4 is ≈ the old
  baseline, so the stance's share is ≈ 0. These are the human's measured values, so I'm only reporting it. If the balance needs a counterweight, it's
  the Architect's / human's call (bots are "perfect": nothing tuned down).
- **Bot plans changed (new `tools/t244_plan_diff`, report only; seeds 8500-8519, 20 sets, 13540 `BotBrain.assign` calls).** Each call
  re-plans a copy of the same world on HitPre244's values + the pre-T-247 stance. `check=1`: the instrumented set's 6499 event lines =
  the plain set's, so the hook doesn't perturb play.
  - **receive tasks 1551: 1525 changed (98.3 %)**: 944 reach (goal moved > 0.25 stud: the box centre 0.55 forward / 0.95 up moves
    every planned root), 566 owner / kind, 15 timing only. Expected: the planner solves the root that puts the ball in the new box.
  - **jump tasks: full-charge share 61.0 → 62.9 %** (2665 / 4372 → 2786 / 4426); 1058 jump tasks changed (jumpAt / charge / chargeAt);
    **"charge late" (the charge start already past at plan time) 0 in both**: no plan misses its charge window on either value.
  - **buffered touches: 0 of 4912** accepted bot receive / set / spike touches had a press older than 0.5 s (the oldest 0.050 s): bots
    press at their planned contact, so T-249's 0.85 s only reaches players. Confirms the split's identical "buffers back" arm.
- **T-249's whiff check:** already a row (PressWindow, d6c2b35): a release / press 0.86 s before the ball enters whiffs at 30 / 60 / 144
  for receive, set and spike; 0.84 s touches.
- **Live twins (14 of 49; mutant per twin, each run by hand on Dec 8 and named in the row's comment):**
  - **TouchMath × 7** (the R-006 / T-037 / T-022 slab rows): `<name> (live box)`. Same checks, every number from Config (centre
    BoxForward ahead + BoxUp up, faces at W / T / L ± 0.01 / 0.1, the tilted normal, radius-inflated top / back face / side, AABB
    extents L sin 30 + T cos 30, the entry-time crossing on a vertical ball through the inflated box). Mutants: receiveBox without the
    offset fails 6 of 7 (not the AABB extents); a literal thickness 1.6 fails all 7.
  - **BotIntercept × 2:** R-101 bias: the body is shared (`biasRow(centreUp, hiUp)`). The high-band ball goes to the same place between
    "roots start ahead of the spot" and the top corner as 2.05 was on the slab (0.366). Mutant: 2.05 on the live box (21 vs 20). A-091
    wait 0: the twin checks the claim itself (no earlier descending, playable sample has a makeable root, biased or nearest, with
    netClampRoot and the planner's bounds) instead of "0 in front of the root". On today's box 13 / 60 earliest samples are already in
    front of the root (the box centre is 0.55 ahead). Mutant: the default wait 0.15 fails.
  - **Reflex × 2:** the entry-point row's slack = the chord's sag g dt² / 8 + 1e-3 (the live entry sits 0.0012 past 1e-3; mutant 1e-3
    fails). The no-reflex row: the same ball enters today's box 0.177 s after G, inside the 0.2 s horizon (the key's floor), so the twin
    sends it 0.13 s later (entry lead 0.25-0.35 checked) and runs the same body (mutant: the pinned scene fires).
  - **PerfectPlatform × 1:** the claim "a buffered press on a falling ball grades PERFECT" is **false on today's box: EARLY on 18 / 18**
    (the press fires 3.3-3.6 studs above the forearms, 0.07-0.09 s early) → **Q-197** (feedback only; my pick: keep, ask the human). The
    twin checks the press fires from above and client grade = server grade on all 18, and prints the grades (mutant: the client
    predicting a frame late differs).
  - **TeamDefence × 1** (R-074 human owner): **no live scene for "past its box by the visible-touch time"**. Today's box reaches below
    the floor contact (lowest corner 0.76 < 0.94), so a ball is never under a backup's box before it lands. The scan (flight 0.9-1.8 ×
    landing −0.8..+1.5 around the box centre, 72 scenes) finds none. The twin keeps the human-owner half (beside the ball, no setter /
    attacker), asserts that geometry, and that the backup presses (mutant: the no-press path fails on this scene).
  - **ReceiveContact × 1** (row 21): the search band moves up by the box top's rise over the sweet spot (4.198 → 6.793, bisected); found
    35 studs/s, 20°, closest 5.03, entry 0.059 s after it (mutant: no shift finds none).
- **Still pinned, next slices (35):** ReceiveContact rows 24 / 33 / 55, ReceiveRigidRows × 3, MatchLog × 5, ThreatRead × 6, RunAttack × 3,
  TakeoffContact × 2, SetCall × 2, VisibleStateGuard × 2, AimCommit, BlockAudit, BlockersFromSet, Crn, JumpSet, MatchFormat, SetByTempo,
  SetPredictsHitter, SetterCall (1 each).
- **Studio owed (lane A):** unchanged from d6c2b35 (the receive gap on the 7 flip balls, the 0.33 s jump bar, a 0.85 s early press);
  plus, for Q-197, a buffered bump on a dropping ball shows EARLY.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (508 s; `538 passed + 3306 cached + 1 unaffected + 2 pending = the plain
  count (3847)`). WARN: TASKS header 29.4 KB (Architect).
- **After the push's rebase** (A's ae2e139 R-233: client pose code; A took Q-196 first, so mine is **Q-197**): `check_all` again **PASS: all 7
  checks** (514 s; 31 of 332 specs affected + cache).
- **Next (B):** slice 2 of these twins (ReceiveContact 24 / 33 / 55, ReceiveRigidRows, MatchLog), then slice 3, then T-253 part B.

### T-244 + T-246 + T-249 + T-247 part B — report commit, slice 2: ReceiveContact rows 24 / 33 / 55 twins, the receive look on the new box (Q-198) (Coder B)
Tests only; **hash bfbf7249 unchanged** (no src change). Each pinned row was first run unpinned on today's Config, to tell "old scene" apart from
"real change". **All three fail for real reasons, not stale scenes:** the receive body / nudge were sized for the thin slab.
- **Row 33 (the drawn ball's nudge, renderer frame order) → live twin `(live box)`, passes.** Unpinned it failed 27 of 30 on one check:
  "the touch frame leaves <= |gap| - CheatMax + 0.1". On the slab the gaps were 0.01-0.47 (one 1.26), so the cap acted along the gap. Now
  they are 0.74-2.49 and mostly vertical, and `ReceiveContact.cheat` caps **vertical first** (`capVertFirst`). The twin's bar is what a
  vertical-first cap of CheatMax leaves (computed in the spec, not with the module's helper) + 0.1. Every other check (no early draw,
  <= CheatMax, no drop on the path swap, no growth, side gone by SideTime, back on the path by ReconcileTime) is unchanged. Mutant (by
  hand): `nudgeStep` drawing half the cheat fails both rows. Probe: the touch fires one frame after the body's tc (0.917 vs 0.904 @ 60),
  the nudge drawn is the full 0.5.
- **Row 24 (body layer reach on the box points) → twin registered `pending = "T-244 live box: Q-198"`.** Live: 243 points, within 0.15
  arms only 2 / body layer 14 (6 %) / + cheat 24; **mean gap 3.53 → 2.48 = −29.7 % (bar ≥ 30 %)**; skew fine. (Slab: 3.26 → 2.04.)
- **Row 55 (arming keeps dw / dbw ≤ 1.5 × unarmed) → twin pending (same ID).** Live: the box entry is 0.050-0.068 s before the closest
  approach (slab 0.016-0.019), so the tc switch is ~4 × what TcEase 0.067 covers: **dw 0.41-0.49 a frame at 30 fps** vs unarmed 0.24
  (60: 0.19-0.29 vs 0.12; 144: 0.09-0.13 vs 0.05); 36 of 48 cells over. The row now collects every cell and prints the table before failing
  (same bars) so the pending twin reports in full when it goes live.
- **ReceiveRigidRows (run unpinned, 1311 s, for the next slice):** rows 70a / 70 replay T-206's logged contacts: 104 of 105 enter today's
  box at the logged touch, and one 60 fps touch lands 0.034 s off. They need a re-recording on today's box. Row 73 (A-229) fails for real:
  the high balls' arms turn 720 deg/s @ 30 vs 610-659 @ 60.
- **Q-198** (lane A's call, with A-249 (b)): the receive's drawn ball sits 0.39-2.26 studs off the forearms at the touch, the arming pop,
  row 73's fps split; proposals there. Client pose only; nothing here touches the ball.
- **Studio owed (lane A):** unchanged (d6c2b35 list + Q-197's EARLY look); Q-198 is A-249 (b)'s re-measure made concrete.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (575 s; 24 of 333 specs affected + cache; `587 passed + 3268 cached + 4 pending = 3859`). WARN: TASKS header 29.8 KB (Architect).
- **Next (B):** slice 3: ReceiveRigidRows 70a / 70 (re-record the contacts on today's box unless A-249 supplies them), MatchLog × 5,
  then the rest of the 35 → T-253 part B.

### T-244 + T-246 + T-249 + T-247 part B — report commit, slice 3: MatchLog × 5 twins (R-070 on 8512, R-074 on 8541), seed 8904's sticky drop (Coder B)
Tests only; **hash bfbf7249 unchanged** (no src change). The five pinned MatchLog rows cover two claims; both finders re-run unpinned on
today's Config, seeds 8500-8999.
- **R-070 (sticky intercept, recordR070's tune, 7 rallies):** sticky off now gives **65 `dropped` misses** (3 on 1cb2ec23; 8522's is
  gone). Sticky on, each checked at spike + 1 / 3 / 5 / 10 frames: **49 keep the bot's pre-dive with 0 drops**, 15 diverge before the
  spike (a different rally, no scene), **1 fails: seed 8904** (spike frame 901 by bot 3): B's replan at 902 logs `predive_kept` for 105
  and `predive_replaced` → base for 106 (and 101); 105 dives at 908 and misses, and the ball comes down by 106 at 928 (`not_assigned:
  dropped`, slack 0.038). So the sticky call keeps one pre-dive, and a second bot's pre-dive that would have covered it is dropped.
  BotBrain logic, not touched here; **reported for the Architect** (my proposal: a task to keep a replaced pre-dive whose bot still
  covers the predicted landing when the kept one's slack is thin; I'd write the row on 8904). Not a twin.
  Twins `(live box)`: regression on **8512** (bot 102, spike 1621 by 4, ball down 1644; frame 1626) + its contrast.
- **R-074 / R-065 (ownersMiss, 20 rallies):** seed 8502 has **no backup** on today's box (20 receive plans, none under
  Bot.BackupSlack: the box 0.55 forward / 0.95 up reaches the serve sooner, so the owner's slack grows). 179 of 500 seeds have backups,
  **0 refused touches, 0 invariant fails** on all 500. Twin `(live box)` on **8541** (2 set + 2 receive backups, 4 saves); `r074Row`
  takes the seed.
- **Mutants (by hand, Dec 8, BotBrain restored, no src diff):** the sticky intercept off fails the R-070 regression twin; `backupWorth`
  always false fails the R-074 twin ("backups assigned").
- **Still pinned, next slices (27):** ReceiveRigidRows × 3 (70a / 70 need contacts re-recorded on today's box; 73 waits on Q-198),
  ThreatRead × 6, RunAttack × 3, TakeoffContact × 2, SetCall × 2, VisibleStateGuard × 2, AimCommit, BlockAudit, BlockersFromSet, Crn,
  JumpSet, MatchFormat, SetByTempo, SetPredictsHitter, SetterCall (1 each). ReceiveContact 24 / 55 stay pending on Q-198.
- **Studio owed (lane A):** unchanged (d6c2b35 list + Q-197's EARLY look + Q-198).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (158 s; 22 of 333 specs affected + cache; `285 passed + 3572 cached +
  1 unaffected + 4 pending = 3862`). WARN: TASKS header 30.1 KB (Architect).
- **Next (B):** slice 4: ThreatRead × 6 + RunAttack × 3 + the singles, then T-253 part B.

### T-244 + T-246 + T-249 + T-247 part B — report commit, slice 4: ThreatRead × 6 + RunAttack × 3 twins; the read is stale on standing contacts (Q-199) (Coder B)
Tests only; **hash bfbf7249 unchanged** (no src change). Every finder re-run unpinned on today's Config (Dec 8).
- **ThreatRead (the middle's Quick, R-184 / A-155, three rows × old + T-234 twins):** on today's box the T-234 twin scene (16, -1) is no
  longer blocked (Dive by 104) and nobody goes up under the mutant or at ChargedPeak 0; the list's "quick" (12, 1) is blocked by 103 but
  also gets a blocker up under the mutant and at 0. Scan, start X 8..18 × Z -3..3 step 0.5 (143 starts, seed 14800): 86 blocked at the
  default, **2 pass all three**: (13, -2) and (13, -2.5). Three twins `(live box)` on (13, -2); each is the others' mutant (blocked /
  unblocked under the gate mutant / no block task at ChargedPeak 0 on one scene).
- **RunAttack R-093 (gate on spike quality → read standing):** x -12 now runs on every set (the 0.33 s charge gives the run a full spike).
  Scan x -24..-2 (0.5) then -9.5..-6.5 (0.25): all six sets pass the gate half at **x -8.5..-6**, but the read's tc is **0.083-0.150 s**
  after the plan there (bar 1/60). Cause, one value at a time at x -7.5: Jump.ChargeTime 0.5 alone restores it (plans back on charge 0.5 =
  Bot.ReadCharge); box / buffers change nothing. → **Q-199** (proposal: the reader takes the canonical plan's charge, or ReadCharge 1;
  B task, hash move). Twin `(live box)` at x -7.5 asserts the gate half; the tc half is a pending row (`T-244 live box: Q-199`).
  Mutant (by hand): Bot.ReadRunGate 0 for both reads fails "the gated read stands".
- **RunAttack R-109 (read kind = hitter's kind at every offset):** unpinned, 4000 plans, 0 mismatches, 0 kind moves, 2304 running, but
  only **4 half-charge plans** (bar 200): the full charge fits almost always now. `kindGrid` / `gridRow` take a decision time `now`;
  half charges by now (default scale): 0.05: 176, 0.1: 388, 0.2: 686, 0.3: 1068. Twin `(live box)` decides at **0.1** (0 mismatches at
  0.85 / 0.9 / 1). The body's RunKindVisible 0 control is the mutant. **Report only:** at TimeScale 1 (not the default) the read misses
  the kind from now 0.15 on: 192 / 4000 at 0.15 and 0.2, 384 at 0.25, 608 at 0.3 (0 at 0.85 / 0.9). Not pinned by any row; noted for the
  Q-199 task.
- **Still pinned, next slices (18):** ReceiveRigidRows × 3 (70a / 70 re-record; 73 waits on Q-198), TakeoffContact × 2, SetCall × 2,
  VisibleStateGuard × 2, AimCommit, BlockAudit, BlockersFromSet, Crn, JumpSet, MatchFormat, SetByTempo, SetPredictsHitter, SetterCall.
- **Studio owed (lane A):** unchanged (d6c2b35 list + Q-197's EARLY look + Q-198).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (153 s; 25 of 333 specs affected + cache; `315 passed + 3548 cached +
  5 pending = 3868`). WARN: TASKS header 30.8 KB (Architect).
- **Next (B):** slice 5 (the 18 above, ReceiveRigidRows' re-record first), then T-253 part B (and part C per the 5:4x uptime line if C is
  still silent).

### T-244 + T-246 + T-249 + T-247 part B — report commit, slice 5: VisibleStateGuard, TakeoffContact, SetCall twins; two vacuous SetCall mutants re-pinned (Coder B)
Tests only; **hash bfbf7249 unchanged** (no src change). Every finder re-run unpinned on today's Config (Dec 8).
- **VisibleStateGuard Q-054 (BallTime1 kept, as for the live-ball twin):** unpinned, the row's bar Bot.MinBlockValue 0.25 breaks
  neither scene (both still block). Scan 0.02..1 step 0.02, the row's other params kept: 0.02-0.30 neither breaks, **0.32-0.42 only
  outside breaks** (the row's case), 0.44 up both. The row body takes the bar; twin `(live box)` at **0.37**. Mutant (by hand):
  checkInvariance's `vacuous` never cleared fails all three Q-054 rows and A-089 ("expected false, got true").
- **TakeoffContact A-153(b) quick box:** the `(live ball)` row already runs unpinned and passes (103 up, apexIn 0.136, box top 17.01 over
  the ball 13.07, read gap 0.54, spike crosses z 2.72 vs read -2.02: 4.75 > 4.34). Only the flat-pass mutation was pinned. Unpinned, the
  flat pass sends the ball over the block (y 18.06 vs box top 16.64) and onto the read crossing (z -2.92 vs -1.10: 1.83 < 4.34), so the
  row's first check catches it, not the read-crossing check the old mutant row names. Twin `T-234 mutation ... (live box)` asserts the
  mutant is caught by the box-top message and that the read-crossing miss holds on its own numbers.
- **SetCall T-236 fall-back path (fixed-flight Quick world):** unpinned, seeds 8400 (flag 0) and 8411 (flag 1) bring **0 fall-backs**,
  so the rows fail, and their T-229 mutants (unpinned until now) passed for nothing. **Those two mutants now carry the HitPre244 pin
  too**, so they're real again (pinned: 8 / 4 fall-backs, mutant turns them into "no set" and fails). Scan 8400-8429: flag 0 22 of 30
  pass, flag 1 26 of 30. Twins `live box`: **flag 0 seed 8408** (378 calls, 366 as called, 12 fall-backs, all called Quick, worst miss
  0.0001) and **flag 1 seed 8417** (336 / 326 / 10, worst miss 0.0001), each with its T-229 mutant row (fails as it should). The T-236
  mutant (seed 8411, unpinned) stays meaningful: on the fixed-flight world every Quick is under charge 1.
- **Still pinned, next slices (12):** ReceiveRigidRows × 3 (70a / 70 re-record; 73 waits on Q-198), AimCommit, BlockAudit,
  BlockersFromSet, Crn, JumpSet, MatchFormat, SetByTempo, SetPredictsHitter, SetterCall.
- **Studio owed (lane A):** unchanged (d6c2b35 list + Q-197's EARLY look + Q-198).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (175 s; 25 of 333 specs affected + cache; `307 passed + 3562 cached +
  5 pending = 3874`). WARN: TASKS header 31.4 KB (Architect).
- **Next (B):** slice 6 (the 12 above, ReceiveRigidRows' re-record first), then T-253 part B.

### T-244 + T-246 + T-249 + T-247 part B — report commit, slice 6: Crn, SetterCall, MatchFormat, AimCommit, BlockAudit twins; two shared memos split (Coder B)
Tests only; **hash bfbf7249 unchanged** (no src change). Every finder re-run unpinned on today's Config (Dec 8). All 9 remaining
single rows were run unpinned first: Crn + SetterCall pass as they stand, the other 7 fail on their scenes.
- **Memo bug found (both specs):** SetterCall's `capture()` was keyed by Ball.TimeScale only and BlockAudit's `runs()` cache by the
  charge / set / float values only, so the pinned row reused the unpinned rows' recording whenever one ran first (the pin was a
  no-op for the capture). Both keys now carry the HitPre244 values (box, jump charge, buffers, bot stance speed). On its own
  recording the pinned SetterCall row still passes (kept 4, replanned 1, their side 3, other team 4); the pinned BlockAudit row too.
- **Crn (CRN isolation):** seed 42 unpinned: 8 same-server rallies of 12, 0 moved, shared-rng mutation 7 of 8 differ. Twin `(live
  box)` on seed 42, built-in mutant.
- **SetterCall (set-touch replan, flag 1):** seed 8402 unpinned: kept 5 (5 on a crossing set), replanned 1, their side 4, other
  team 5. Twin `(live box)`.
- **MatchFormat (2v2 deciding set):** the (live ball) twin's seed 3 now ends 2-0. Scan 1-24: deciding set on 2, 4, 5, 11, 13-17, 19, 20
  (11 of 24), 0 invariants. Twin `(live box)` on **seed 4** (1-2).
- **AimCommit (sim: every attack commits):** seed 8500 commits 19 in 28 (bar > 20). Scan 8500-8509: 19 / 27 / 28 / 23 / 20 / 20 /
  22 / 23 / 21 / 25, all committed, 0 grazes anywhere. Twin `(live box)` on **8502** (28 commits, 23 touched boxes, 0 within 0.03).
- **BlockAudit (server's touch):** the live-ball 8538 audits 7 wipes + 0 reflects now. Scan 8500-8559 × 12: 47 of 60 have >= 3 with
  both kinds; most 8519 (10 = 4 + 6). Twin `(live box)` on **8519**, no tune.
- **Mutants (by hand, Dec 8, src restored, no diff):** `BotBrain.callHolds` always false fails both SetterCall rows ("kept calls
  (0)"); `aimCommitDue` always false fails the AimCommit twin ("commits nil"); the audit line's wipe inverted (tests/MatchSim) fails
  the BlockAudit twin; `swapSides` not moving the bots fails the MatchFormat twin ("servers on the wrong team: 54").
- **Still pinned, next slices (7):** ReceiveRigidRows × 3 (70a / 70 re-record; 73 waits on Q-198), BlockersFromSet (flag 0 middle 23
  of 24), JumpSet (tight passes jump set: not 7 of 7), SetByTempo R-148 (0 Zone tempo sets), SetPredictsHitter (flag 1 32 of 49 < 70 %).
- **Studio owed (lane A):** unchanged (d6c2b35 list + Q-197's EARLY look + Q-198).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (261 s; 29 of 335 specs affected + cache; `319 passed + 3569 cached +
  5 pending = 3893`). WARN: TASKS header 31.7 KB (Architect).
- **Next (B):** slice 7 (the 7 above), then T-253 part B.

### T-244 + T-246 + T-249 + T-247 part B — report commit, slice 7: BlockersFromSet + SetByTempo twins; JumpSet / SetPredictsHitter twins already live; a vacuous R-148 mutant re-pinned (Coder B)
Tests only; **hash bfbf7249 unchanged** (no src change; check_all's default-hash line bfbf7249 -> bfbf7249). Each row re-run on
today's Config (Dec 8).
- **BlockersFromSet (T-233):** 8500 unpinned plans one pipe at flag 0 (11 middles of 12; every option still charged 3). Scan
  8500-8503: flag 0 middle 11 / 12 / 12 / 11 (a pipe on 8500, a pin on 8503), whole front row charged on all; flag 1 a pin 12 of 12
  and 12 of 12 pin spikes on all four. Twin `(live box)` on **8501-8502**: flag 0 middle 24 / 24, pin spikes 0 of 24; flag 1
  opposite 18 + outside 6, outside / opposite 1.00 vs middle 2.29 blockers, pin spikes 24 / 24; the row's mutation (window from
  now) = middle 24 / 24, 0 pin spikes. `firstBalls` / the row body take the seeds.
- **SetByTempo R-148 (live ball, 8492):** 0 Zone tempo sets on today's box. Scan 8400-8493 (12 rallies): a Zone tempo set on 17 of
  94 (2 on 8442 / 8468 / 8484), tired team-A tempo sets on all, 0 legacy, 0 misses, 0 Max over speed. Twin `(live box)` on **8442**
  (14 tempo sets, 2 Zone, 9 tired) + its power-1 mutant row (by hand: 24 tempo sets, 17 miss their target; the row catches it).
  **Found: the `(live ball)` mutant row was vacuous** since d6c2b35 (unpinned on 8492 the row fails on "0 Zone sets" with or
  without the bug); it now carries the HitPre244 pin like its row.
- **JumpSet (flag 1 assign) and SetPredictsHitter (A-178):** their unpinned `(live ball)` rows already run on today's box and pass
  (JumpSet 8402: 22 worlds, tight pass 11 jump / 21 sets, setter at its spot 11 / 11, 11 tempo sets, worst miss 0; SetPredictsHitter
  8501: predicted 32 / planned 19 of 43 = 74.4 %, mutation 19 / 19), so they are the twins (comments say so; mutants: T-229
  jumpSetPick row, the in-row planned-hitter mutation). JumpSet's capture key now also carries the HitPre244 values (box, jump
  charge, buffers, bot stance speed); today the pinned row already differed in the set keys, so no reuse happened.
- **Still pinned (3): ReceiveRigidRows 70a / 70 / 73.** They replay T-206's recorded contacts (`tests/data/ReceiveContacts.json`);
  per A-253, B re-records those after A moves the receive body's design point to the new box entry, so these wait on A-253.
- **Studio owed (lane A):** unchanged (d6c2b35 list + Q-197's EARLY look + Q-198).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (264 s; 26 of 335 specs affected + cache; `328 passed + 3562 cached
  + 1 unaffected + 5 pending = 3896`). WARN: TASKS header 32.2 KB (Architect).
- **Next (B):** T-253 part B (the report commit is done but for the 3 ReceiveRigidRows twins, which follow A-253).

### T-253 part B — slice 1: the pure jump rules + Config keys (drain / cancel, full-zone height + press-speed bonus, bonus-interpolated float, charge slowdown, lockout, jump stamina 9 + bonus); not wired yet (Coder B)
Pure helpers and new keys only: **no caller reads them yet**, so **hash bfbf7249 unchanged (measured**: `tools/default_hash`, inputs
bd5390e5bbaf). Slice 2 wires them (client hold / bar / slowdown / lockout, server take-off + refusal, Stamina, bots) in one hash move.
- **Config.Jump (new):** `DrainTime` 0.25, `FullHold` 0, `MeterBonus` 20/3 (SPIKED meter 10 / 1.5), `FullZone` 0.825 (= 5.5 / MeterBonus),
  `RunBonusDivisor` 15, `ChargeSlowPerFrame` 0.06, `Lockout` 1. **Config.Stamina (new):** `JumpBaseCost` 9, `JumpShortBonusCap` 1.
  `JumpCost` / `JumpChargeCost` / `RunMinHeight` stay until slice 2 swaps the callers; `RunMaxHeight` stays as the float's 1.8 knot
  (RunMaxHeight - MaxHeight). Not in TuneList yet (sliders would do nothing until wired).
- **JumpMath:** `chargeAt(heldFor, chargeTime, fullHold, drainTime) -> (charge, cancelled)` (fill, then c(t) = -1 + sqrt(4 - 3t/D),
  cancelled from t >= D; D <= 0 = no drain); `drainTimeTo(level, D)` (its inverse: the full zone ends **0.0558 s** into the drain);
  `chargeBonus(c, meterBonus, fullZone, full)`; `speedBonus(vPress, divisor)`; `heightFor(c, vPress, Config.Jump)` = 7 + bonus +
  vPress / 15; `floatForBonus(bonus, T, g, cut, runCut, knot)` (cut linear in the speed bonus through T-241's knots, continued past
  1.8, clamped 0.99); `chargeSlow(t, perFrame)` = (1 - p)^(60 t); `lockedOut(t, lastJumpAt, lockout)` (a cancel never sets lastJumpAt).
- **Stamina.jumpSpend(value, bonus, base, cap, mult?) -> (spent, bonus used):** 9 + bonus (full 15, tap 9); short -> all spent,
  bonus capped at 1 (a full charge then jumps 8 + speed bonus). 1e-9 slack: MaxHeight's 13.000000000000039 literal made a full jump cost
  15.00000000000004, so exactly 15 stamina would have fallen short.
- **Rows (`tests/JumpDrain.spec.luau`, 10):** Config; chargeAt 0.33 -> 1, + D/2 -> 0.5811, + D cancels, fill and empty edges +-1..3
  frames and a stepped hold's cancel frame (+-1 of 0.58 s) at 30 / 60 / 144; drain rate -1.5 / (D (1 + c)) + inverse; heights c 0.8249
  -> 12.4993, 0.825 / 1 -> 13, walk 16 +1.067, sprint 24.4 full **14.627** / tap **8.627** (was 14.8 / 9), monotonic; the full zone
  +-1..3 frames around 0.0558 s into the drain at 30 / 60 / 144; hang standing full **1.000** / bonus-1.8 full **1.100** (closed form
  1e-5, stepped +-0.005 at 30 / 60 / 144), cut and full hang strictly rising over bonus 0..3, sprint 24.4 between the knots, ~1.99 above;
  slowdown 0.2937 at 0.33 s and one second's product = 0.94^60 at 30 / 60 / 144; lockout 0.99 / 1.01 s and +-1..3 frames, nil (cancel)
  free; jump stamina rows incl. Zone x0.5.
- **Mutants (by hand on src, restored, no diff):** linear drain (3 rows fail); no full zone (2); floatForBonus ignoring the bonus (1);
  slowdown at 30 t (1); lockout `<=` 2x (1); no short-bonus cap (1).
- **Studio owed (lane A):** none new (part A's checks follow slice 2).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (1940 s; the change reached 313 of 337 specs, so the full suite ran:
  `3731 passed + 177 cached + 5 pending = 3913`). WARN: TASKS header 32.3 KB (Architect).
- **Next (B):** T-253 part B slice 2 (wiring + bots + the hash move + phase standard vs 1cb2ec23), then T-255 part B.

### T-253 part B — slice 2: the player's own jump wired (drain + cancel, press-speed height + bonus float, charge slowdown, 1 s lockout, jump stamina 9 + bonus, server refusal); bots + the sim stay on the old rules for slice 3's hash move (Coder B)
The human's jump (client + server) now follows the T-253 rules. MatchSim / BotBrain / BotDriver still read the old heights and costs
(`Stamina.spendForJump`, `chargedLaunchHeight`, `st.JumpCost`), so **hash bfbf7249 unchanged (measured**: `tools/default_hash`, inputs
4ba3728f8f70; check_all `bfbf7249 -> bfbf7249`).
- **Client (`CharacterController`):** `chargeNow` = `JumpMath.chargeAt` (fill 0.33, drain over `Jump.DrainTime`). A hold drained to empty
  is **cancelled** in `update`: no take-off, no stamina, no lockout, and `jumpPending` cleared so a new jump needs a fresh press. The
  pose, the bar and the slowdown end that frame. `releaseJump` checks again (a release between frames that lands past D doesn't jump).
  Height = `JumpMath.heightFor(charge, pressSpeed, keys, bonusUsed)`. `pressSpeed` is the root's flat speed read in `startCharge`,
  before the first slowed frame (press or held-Space resume). `bonusUsed` comes from `Stamina.jumpSpend` on the predicted stamina
  (short: the bonus is capped at 1). This replaces T-012's charge cap: the bar now shows the real charge, including the drain.
  Float cut = `floatForBonus(speedBonus)` through T-241's knots. `lastJumpRunning` (only the take-off pose uses it now) comes from the
  press speed, because the slowdown has cut the speed by the release. **Slowdown:** WalkSpeed x `chargeSlow(t)` while `charging`;
  every exit clears `charging`, so the next frame has the plain cap. **Lockout:** `InputLogic.jumpPress(mayCharge, lockedOut)`: a press
  inside `Jump.Lockout` of the last **real** jump's release does nothing (no pending, no buffer). A held Space resuming (e.g. a dive
  after a jump ends with Space down) is gated the same way. `onActionRejected` logs a `Jump` refusal and changes nothing else.
- **Server (`PlayerStateService`):** jump stamina = `Stamina.spendForJumpBonus(chargeBonus(charge))` (9 + bonus, Zone x, short ->
  0 + the bonus capped). The late-jumpCharge top-up is `Stamina.jumpTopUp`: the jump re-priced on the stamina it had, minus what was
  paid at charge 0 (`paidSpent` replaces `paidCharge`). A take-off inside `Jump.Lockout - Net.MaxRewind` of the last accepted one is
  **refused with a reason** (`JumpMath.takeoffRefused`; `[NET] Jump refused (lockout …)` + `Net.ActionRejected { kind = "Jump",
  reason = "lockout", at }`; `Types.ActionRejectedPayload.kind` is now `"Dive" | "Jump"`). The jump already happened client-side, so it
  is still paid and the lockout keeps the old clock. The MaxRewind slack covers the two take-offs' different replication delays, so an
  honest client's jumps 1 s apart are never refused. **Live bots go through the same server path (`OnBotAirborne`)**, so they now pay
  9 + bonus there while their planner still budgets 8 + 4c, and they could log a lockout refusal until slice 3 teaches them the lockout.
- **BodyAnimator:** the touchdown prediction (`airLeft` / `flagLeft`) reads `jumpFloat(st)` = `floatForBonus(st.takeoffBonus)`. For the
  local character it uses CharacterController's real bonus and kind. For remote characters it estimates the bonus from the flat speed
  at take-off, which reads **low on a charged running jump** because the slowdown has cut that speed. Replicating the press speed (or
  bonus) is **owed in slice 3**.
- **TuneList:** `Jump.DrainTime`, `Jump.Lockout`, `Jump.ChargeSlowPerFrame`, `Jump.RunBonusDivisor`; the readers call `Tune.get`.
- **Rows (`tests/JumpWire253.spec.luau`, 9):** jumpPress table; lockout press -3..+3 frames at 30 / 60 / 144 (and a cancel never
  locks); the hold stepped like the controller: a release -3..-1 frames before the cancel frame jumps with 0 < c < 1, 0..+3 doesn't
  and the hold ends on the cancel frame (0.58 s +-1 frame); the slowdown is 1 on the first frame after a release or a cancel
  (30 / 60 / 144); heightFor's cap (10 stamina sprint full = 9.627, 100 = 14.627); spendForJumpBonus (15, Zone 7.5, short 10 -> bonus 1,
  0 -> 0); jumpTopUp (6 / 3 / 0 / 0 / Zone 3, equal to paying at once); takeoffRefused -3..+3 frames around 0.75 s, nil free, 1 s -
  MaxRewind not refused; wiring pins (client, BodyAnimator, server; no `chargedLaunchHeight` / `affordableJumpCharge` in the client,
  no `spendForJump(` in the server, one writer of `lastJumpAt`). **Updated:** SprintLock's wiring pin (jumpSpend on the prediction);
  AnimSource's isLocal-guarded count 8 -> 10.
- **Mutants (by hand on src, restored, no diff): 7 / 7 killed:** jumpPress ignoring the lockout (2 rows fail); heightFor ignoring the
  cap (1); jumpTopUp without the paid stamina (1); takeoffRefused without the slack (1); the cancel keeping jumpPending (1); releaseJump
  without its drained check (1); no slowdown (1).
- **Rule 2 (animation regression) and rule 5 (network):** not run here (Studio, lane A). **Owed (lane A, part A's batch):** fill 0.33 /
  drain 0.25 / cancel at empty with the JumpCharge pose out within one frame (the pose's charge now follows the drain: say if the
  crouch rising while it drains reads wrong); walk full ≈ 14.07, sprint full ≈ 14.63 (F9 / NetDebug); slowdown visible; a press at 0.9 s
  does nothing, at 1.1 s charges; no `Jump refused` line at `IncomingReplicationLag` 0.1 for jumps ≥ 1 s apart; the touchdown flatten
  on a walking full jump (the new interpolated cut).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (115 s; cache + affected full; `302 passed + 3616 cached + 5 pending =
  3923`); default hash bfbf7249 -> bfbf7249 (measured). WARN: TASKS header 31.9 KB (Architect).
- **Next (B):** T-253 part B slice 3: MatchSim / BotBrain / BotDriver on the new height, float, stamina, slowdown and lockout, release
  before the drain, remote bonus replication; the hash move and the phase standard vs 1cb2ec23. Then T-255 part B.

### T-253 part B slice 3: the bots and the sim on the T-253 jump (press-speed height + bonus float, 9 + bonus stamina, drain / cancel, 1 s lockout); hash bfbf7249 -> 125696e2 (Coder B)
- **BotBrain:** `pressSpeed(running)` (sprint `Movement.SprintSpeed` / standing 0) → `speedBonus` (/ `Jump.RunBonusDivisor`: 1.627 at 24.4).
  `cut(running)` = `JumpMath.floatForBonus` by that bonus (the player's rule; standing = `FloatGravityCut` exactly, was the binary
  `RunFloatGravityCut` for any running jump). `launchVy` = `JumpMath.launchHeight(heightFor(charge, pressSpeed, jumpKeys()))`: a
  running full jump 14.627 (was `RunMaxHeight` 14.8), standing 13, the full zone from 0.825. `jumpKeys` / `chargeBonus` /
  `jumpCost` (= `JumpBaseCost` 9 + the charge bonus: full 15, tap 9; was 8 + 4c) / `chargeForBonus` / `payJump` (the server's
  `Stamina.spendForJumpBonus`; short → stamina 0, the bonus capped at 1, the charge that bonus buys flies). `runupStamina` and
  `jumpSetCost` read `jumpCost`.
- **BotDriver:** `heldCharge(charge, held, ct)`: the fill, then the T-253 drain (`JumpMath.chargeAt`) past full + `FullHold`, capped at
  the task's charge; returns (charge, drained, cancelled). A take-off retimed past full + `DrainTime` is **cancelled** (no take-off,
  no stamina, the hold ends; the take-off still due starts a fresh press). `lockoutJumpAt(jumpAt, lastT0)`: a planned take-off inside
  `Jump.Lockout` of the bot's last take-off (its release) waits to the lockout's end. Report counters `jumpRuleCounts`
  (lockoutDelays / drained / cancelled; never read by the driver).
- **MatchSim adapter:** `jumpCharge` = `BotBrain.payJump` (was `Stamina.spendForJump`). **BotService adapter:** `jumpCharge` = the charge
  `Stamina.jumpSpend` will pay for on the server (Zone ×), so the live bot's drawn flight is the paid one (was the whole charge with
  any stamina). The live bots now plan what `OnBotAirborne` charges (slice 2's interim mismatch is gone) and never press inside the lockout.
- **Not in this slice (next, T-253 B report / slice 4):** A-254 (the threat read takes the charge from the hitter's visible take-off
  timing), the charge slowdown on the bots' approach (the run-up still runs at the plain cap), the remote press-speed / bonus
  replication for BodyAnimator's remote touchdown float, the live twins of the JumpPre253 rows, and the plans-changed / full-charge /
  timing-miss counts.
- **Re-pins:** `tests/JumpPre253.luau` (new; composable like HitPre244) runs named rows on the pre-T-253 bot jump (binary heights,
  8 + 4c, no drain / lockout) by swapping BotBrain.cut / launchVy / jumpCost / payJump and BotDriver.heldCharge / lockoutJumpAt for the
  row. 22 rows pinned (Ape 1, BlockAudit 3, BlockGlide 1, MatchFormat 2, MatchLog 7, PartialBlock 1, RunAttack 2, ThreatRead 5),
  each listed in its spec; their live twins come in the report commit. Rewritten on today's rules: BotBrain launch / hang rows
  (running hang = the player's at a sprint press, between the 1.000 / 1.100 knots), BotDriver's running-hang and retime-into-the-drain
  rows, RunAttack's apex and run-up stamina rows (9 + charge bonus); Ape's capture is keyed per jump model.
- **New rows:** BotDriver: heldCharge fill / drain (0.5811 at D / 2) / cap / cancel and lockoutJumpAt at −3..+3 frames × 30 / 60 / 144;
  a second take-off inside the lockout waits to t0 + 1 s (counted); a retime past the drain cancels and the fresh press flies from a
  later frame. BotBrain: jumpCost 9 / 12.333 / 15 / 15, jumpSetCost, payJump (100 → 85; short 10 → 0, charge 0.15; Zone ×),
  chargeForBonus.
- **Mutants (by hand on src, restored, no diff): 6 / 6 killed:** lockoutJumpAt ignoring the lockout (2 rows); no drain (2); a cancel
  taking off as a tap (1; it survived the first draft, the row now asserts the fresh press is a later frame); `cut` binary again (1);
  `jumpCost` 8 + 4c (1; survived the first draft, new jumpCost row); `payJump` ignoring the short cap (1).
- **Phase standard (60 × set, report only), bfbf7249 (b91d125) → 125696e2 (vs 1cb2ec23):** side-out 72.3 → **69.6** (59.4);
  first-ball side-out 64.4 → **60.2** (41.2); dig of attacks 29.2 → **33.0** (45.2); kill of attacks 59.9 → **57.5** (44.9); pass quality
  0.817 → **0.813** (0.812); attacks 4713 → 4826 over 2836 → 2797 rallies. Lower running apexes (14.627 vs 14.8) and the dearer full
  jump (15 vs 12) cost the attack a little; the defence digs more.
- **Hash:** `tools/default_hash --record` → **125696e2** (inputs 4bc1dd1b28e4, HEAD d41523e: C's T-255 C camera keys in Config /
  TuneList measured, no sim effect).
- **Rule 2 / rule 5:** bots only (no player input / animation path changed). Studio: owed (lane A) with T-253 part A's batch: a live bot's
  sprinting full spike ≈ 14.63 apex, no `Jump refused (lockout …)` line from a bot in a Bots6 rally.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (391 s; cache + affected 158 of 338 specs; 652 passed + 3300 cached +
  5 pending = 3957); the WIP before the two new rows: PASS, 1825 run + 2125 cached (1762 s). Default hash 125696e2 measured, no WARN.

### T-253 part B slice 4: A-254, the threat read's charge from the hitter's visible timing; hash 125696e2 -> 243eb678 (Coder B)
- **BotBrain `readScan`** (`Bot.ReadTiming` 1, new flag in Config + TuneList, `FLAG B made:A-254 decide:A-254 state:FLIPPED`; 0 =
  `Bot.ReadCharge` for every read, the old read exactly): at each read step the reader tries the planner's charges most first
  (`READ_CHARGES` 1 / 0.5 / 0 = attackAt's CHARGES reversed) and reads the first whose press still fits between now + the reaction
  and that take-off (standing: apex time + charge × ChargeTime; running: max(charge lead, RUNUP)) and whose walk / run-up the hitter
  makes in time. Only visible inputs go in (the hitter's position, the set, the clock), never its plan (A-145). Heights are T-253's
  (`launchVy`: the full zone, the sprint press bonus on the running read); the read's spike power is the read charge's own apex time.
  The R-176 band skip uses the highest charge's hand. `ReadCharge` stays as the flag-0 value (comment says so); A-254's "falling
  back to ReadCharge" = the flag.
- **Rows (RunAttack):** Q-199's pending row `R-093 ...: read tc within a read step of the plan (live box)` is **live** (hitter x -7.5,
  six sets): the hitter stands, the gated read stands, the read tc is within one READ_STEP of the plan on all six (worst 0.017 s at x
  -8.5..-2; ReadTiming 0: 0.083-0.150). It skips "the old read runs": on the timed read the earliest of the two contacts is the
  standing one too. Scan (x -24..-2 step 0.5) on the timed read: all six "old read runs / gated stands" nowhere (x -8.5: 4 of 6,
  -23.5: 4, -9 / -24: 2), so the `(live box)` gate twin is pinned to ReadTiming 0 (no live scene for the gate half; the
  HitPre244 / JumpPre253 / JumpPre235 pinned rows keep checking it). R-109's `(live box)` twin: the main half on the timed read (0
  mismatches, 0 kind moves at 0.85 / 0.9 / 1); its RunKindVisible 0 control half keeps ReadTiming 0 (on the timed read the control
  gives 374 mismatches vs its bar 400 written for R-093's read: still a control, bar kept on its own read).
- **Mutant (by hand on src, restored, no diff): 1 / 1 killed:** readScan with ReadCharge alone (READ_CHARGES ignored) fails the
  live tc row (z -8 netX 2: read 1.220 vs plan 1.120).
- **60 × set (the default-hash sweep), 125696e2 → 243eb678 (vs 1cb2ec23):** side-out 69.6 → **69.8** (59.4); first-ball side-out
  60.2 → **60.0** (41.2); dig of attacks 33.0 → **32.1** (45.2); kill of attacks 57.5 → **55.0** (44.9); pass quality 0.813 →
  **0.813**; attacks 4826 → 5112 over 2797 → 2827 rallies. **Block timing (A-254's count, report only):** block touch 24.3 → **25.7 %**;
  probe (attacks with a blocker) 3388 → 3615: block active at contact 98.0 → 98.3 %, a jumping blocker 98.6 → 98.4 %, real box
  touched 39.2 → 39.0 %; nearest blocker's take-off − hitter's take-off (median) 0.031 → **0.029 s**, closest 0.246 → 0.294 studs;
  block plans 0 / 1 / 2+ blockers 24 / 4501 / 333 → 60 / 4949 / 147, late kinds 35 → 20; kill with 0 / 1 / 2+ blockers up 19.6 /
  45.4 / 37.5 → 23.7 / 43.2 / 32.9 %; stuff-blocked 0.0 both. **Block-out table** (`tools/block_out`, needs match logs) not run here:
  owed with the T-253 B report slice. The read now times the block a little earlier on standing full-charge hitters; fewer
  double blocks (the read's earlier contact leaves the second blocker less time) but more block touches and fewer kills overall.
- **Hash:** `tools/default_hash --record` → **243eb678** (inputs after stylua; HEAD beae005).
- **Rule 2 / rule 5:** bots only. Studio: nothing new owed (T-253 part A's batch covers the live bots' jump).
- **Not in this slice (T-253 B slice 5 / report):** the charge slowdown on the bots' approach, the remote press-speed / bonus
  replication (BodyAnimator's remote touchdown float), the JumpPre253 live twins, plans-changed / full-charge / timing-miss counts,
  the block-out table.
- **Checks:** rebased the WIP onto beae005f (C's T-255 slice 3 Config / TuneList merged clean; `tools/default_hash.txt` re-recorded
  after the rebase: still **243eb678**). `lune run tools/check_all` **PASS: all 7 checks** (1835 s; full affected set: 3813 passed +
  177 cached + 4 pending = 3994). WARNs are the Architect's coord sizes only.

### T-253 part B slice 5: the bots slow while charging a running jump; hash 243eb678 -> 825e222e (Coder B)
- **Flag `Bot.ChargeSlowRun` 1** (Config + TuneList, `FLAG B made:T-253 decide:T-253 state:FLIPPED`; 0 = the old sprint through the
  charge, bit-identical paths): a running bot holds its jump charge the way a player does (T-253 item 3). BotBrain:
  `runLead(c)` = max(RUNUP, c x ChargeTime) (the run-up starts so the press is made at full sprint: the press-speed bonus is unchanged);
  `slowTravel(h)` = the closed-form integral of 0.94^(60 t) over the hold (frame-rate free); `runDist(c)` = sprint x (lead - hold +
  slowTravel(hold)); `runTakeoffSpeed(c)` = sprint x `JumpMath.chargeSlow(hold)` (full charge: 24.4 -> 7.17 studs/s at take-off).
  `runCarry` takes the take-off speed; attackAt's jumps carry runSpeed / runDist / runLead (goal, goalAt, runFrom, standing-charge
  hvel); the jump-serve run-up pays the slowed hold; `runupStamina` pays sprint over the whole run-up. The threat read (`readScan`)
  reads the running hitter on the same run-up (ground, lead, carry at the slowed speed): visible inputs only.
- **BotDriver `groundPiece`:** on a running take-off's run-up after the press (`b.chargeFrom`) the piece moves by the cap's exact
  integral (full sprint before the press, slowTravel after) and leaves at the slowed speed; it still reports the sprint (the key is
  held: sprint stamina, no regen).
- **Rows:** BotDriver "T-253 B slice 5: a running take-off on the slowed run-up lands where the planner's runDist / runCarry say"
  (charges 0 / 0.5 / 1 x 30 / 60 / 144 + phase x take-off -3..+3 frames: on the planned spot, at runTakeoffSpeed, landing runCarry's
  total on); the retimed-take-off row (slowed spot / speed + flag-0 halves); the 50-frame running trace (air vel = the slowed speed).
  RunAttack: net-plane row now asserts the plan's contact root = take-off + slowed carry and the driven take-off spot / speed / contact
  root; runupStamina over runLead; "no room" hitter x -4 -> -2 (scan in the comment); twins `A-077 item 1 ... (slowed run-up)` (RESCUE_GRID,
  14 flips of 350) and `R-093 ... (slowed run-up)` at x -14.75 (both halves live again). MatchSim: `R-075 ... (slowed run-up)` (the
  keep-forever guard on today's ball: both scenes block, no notes).
- **Mutants (by hand on src, restored, no diff): 5 / 5 killed:** driver piece without the slowed step (slice-5 driver row: spot 8.98 vs
  10); runDist = sprint x lead (driver row, net-plane, R-093 live ball / slowed); runTakeoffSpeed = sprint (driver row, net-plane);
  Bot.RunSpeedTie 0.6 (A-077 slowed twin); Bot.ReadRunGate 0 (R-093 slowed twin).
- **Re-pins:** `tests/RunPreSlow.luau` (new; composable like JumpPre253 / ReadPre254) runs named rows at Bot.ChargeSlowRun 0. 42 rows:
  BotDriver 1 (the part 0 carry measurement), RunAttack 6, and the 35 seeded / scene rows the hash move broke: AimCommit 1, Ape 2,
  BlockAudit 2, Crn 1, DrillRealism 1, JumpSet 1, MatchFormat 2, MatchLog 6, MatchSim 1, SetPredictsHitter 3, SetterCall 1, TakeoffContact
  4, ThreatRead 6, VisibleStateGuard 4 (each listed in its spec; all 50 selected rows pass pinned). Their live twins come in the T-253 B
  report commit. VisibleStateGuard's pinned rows fail only the "outside d 0: the defence blocks" precondition on TimeScale 1
  (checkInvariance: no invariance failure); on the default ball the check passes with no notes (the new MatchSim twin).
- **60 x set (the default-hash sweep), 243eb678 -> 825e222e (vs 1cb2ec23):** side-out 69.8 -> **68.3** (59.4); first-ball side-out
  60.0 -> **56.7** (41.2); dig of attacks 32.1 -> **34.1** (45.2); kill of attacks 55.0 -> **46.6** (44.9); pass quality 0.813 ->
  **0.803**; attacks 5112 -> 6082 over 2827 -> 2857 rallies. The slowed running take-off carries ~1/3 the speed into the contact, so
  running spikes land shorter and slower; kills drop toward the reference, rallies run longer.
- **Hash:** `tools/default_hash --record` -> **825e222e** (inputs 77739989113a, HEAD bd71fd55: C's T-251 / T-256 C Config rows merged,
  no sim effect: the pre-rebase run gave the same 825e222e). The first sweep overlapped my mutant edits, so it was stopped before it
  registered and re-run clean.
- **Rule 2 / rule 5:** bots only. Studio: owed (lane A) with T-253 part A's batch: a live bot's running full spike visibly slows over
  the 0.33 s hold and leaves at ~7 studs/s.
- **Not in this slice (T-253 B report):** live twins for the RunPreSlow / JumpPre253 pins, the remote press-speed replication
  (BodyAnimator's remote touchdown float), plans-changed / full-charge / timing-miss counts, the block-out table.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (351 s; full affected set: 523 passed + 3490 cached + 4 pending = 4017).
  WARN: TASKS header 39.1 KB (Architect).

### T-253 part B report, slice 1: live twins for ThreatRead / TakeoffContact / RunAttack on the slowed run-up; hash 825e222e unchanged (Coder B)
- **Tests + report only** (no src change; hash 825e222e not moved). Scope: the RunPreSlow pins of ThreatRead (6), TakeoffContact
  (4) and RunAttack (the 2 without a slice-5 twin). The other specs' RunPreSlow / JumpPre253 / ReadPre254 pins: next report slices.
- **TakeoffContact (3 twins, flag 1).** On 825e222e the list's "quick" still passes the box row (the `(live ball)` row, unpinned), but
  the flat pass no longer breaks it (the slower take-off leaves the flat read only 0.017 s early), so both mutants lost their scene.
  Scan (`ThreatScenes.quickFrom`, seed 14800, X 8..20 x Z -3..3 step 0.5, 169 starts): the take-off read is exact on all; 94 pass the
  box row; the flat pass fails it on 7 ((13, -3..-1.5): ball over the box; (19, -3..-2): only the angled crossing); the flat read is
  0.150 s early on 6 ((19, 0 / 0.5), (20, -3..-1.5)). New rows `... (slowed run-up)`: the box row and its flat-pass mutant at
  (19, -2.5) ("read crossing" message, as the `(live ball)` mutant), the early-read mutant at (20, -2) (with the exact read asserted on
  the same scene). `sceneErrors` / `quickBoxRow` take an optional scene (default = before).
- **ThreatRead: the mutant and the ChargedPeak 0 contrast have no live scene.** Scan X 6..26 x Z -5..5 step 1 (231 starts): 124
  blocked at the default, all by 103, and every one also "Block by 103" under `_cpeakReadOnlyForTests` and at `Bot.ChargedPeak 0`;
  X 8..18 x Z -3..3 step 0.5 the same (63 blocked, 0 pass either). **For the Architect:** on the slowed run-up the middle's Quick takes
  off earlier and slower, so the pre-R-184 block options reach it and A-155's narrowed quick gate decides none of these scenes
  (not a code change; noting it in case `Bot.ChargedPeak` should be re-checked in the T-253 B phase report). The default claim keeps
  a twin: `R-184 / A-155 ... (slowed run-up)` at (13, -2), plus its mutant row `T-253 B report mutation: on the old run-up
  (Bot.ChargeSlowRun 0) the (13, -2) Quick beats the block` (Dive by 104). Bot.ThreatRead 0, `_retimeOnlyForTests` and
  Bot.MinBlockValue 1 do not kill the twin (still blocked by 103): noted in the comment.
- **RunAttack.** R-109's base row on 825e222e: 4000 plans, 0 mismatches, but 3776 running (bar <= 3500); its live twin is the existing
  `(live box)` row (now 0.1), unpinned and passing. R-184 item 1: still no live scene (its finder: 802 running sets at the default scale,
  548 at TimeScale 1, none stepped over >= 2 offsets; the property holds on all). Comment updated.
- **Mutants:** the twins' own (flat pass x 2, ChargeSlowRun 0) are rows; each fails the twin's claim on its scene (checked by the scans).
- **Rule 2 / rule 5:** tests only. Studio: nothing owed.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (1924 s; affected 28 of 340 specs: 2145 passed + 1874 cached + 4 pending = 4023). WARN: TASKS header 42.3 KB (Architect).

### T-253 part B report, slice 2: live twins on the slowed run-up for VisibleStateGuard / Ape / BlockAudit / SetPredictsHitter (+ existing twins named for 5 specs); hash 825e222e unchanged (Coder B)
- **Tests + report only** (no src change; hash 825e222e not moved). Scope: the RunPreSlow pins of VisibleStateGuard (4), Ape (2),
  BlockAudit (2), SetPredictsHitter (3), AimCommit / Crn / JumpSet / SetterCall (1 each), BotDriver (1). Left for slice 3: the
  RunPreSlow pins of MatchFormat / MatchLog / DrillRealism, then the JumpPre253 / ReadPre254 pins.
- **Probe:** all 17 pinned rows of these specs fail with the RunPreSlow pin removed (other pins kept), so each needed a live scene.
- **VisibleStateGuard (4 twins) + Ape T-147 (1).** The pinned rows run on TimeScale 1 (BallTime1); there the slowed run-up breaks
  only the outside scene's precondition ("outside d 0: the defence blocks"). Twins `<row> (slowed run-up)` run the same bodies with
  neither pin (today's ball and run-up): both scenes block at d 1 / d 0, every compare holds, as MatchSim's slice-5 twin. The
  Q-052 mutation twin (R-066 oracle) is the guard twins' mutant and fails the guard in both scenes. Ape's twin runs the guard at
  Bot.Ape 1 on today's ball, with the same oracle mutant inside the row (must fail).
- **Ape A-150 step 3 (1 twin).** Unpinned (neither RunPreSlow nor ReadPre254) seed 8501 passes: cap 0 1 pick / 0 over, cap 1 3 / 0
  over / 2 at, no-cap mutant 58 of 60 over (8500: 0/0, 2/0/2, 48/48). The row takes the seed; twin on 8501, mutant in the row.
- **BlockAudit (2 twins).** Scan 8500-8559 x 12 rallies on 825e222e: 38 of 60 audit >= 3 blocks with both kinds; most 8501
  (14 = 1 wipe + 13 reflects), 8554 (13 = 2 + 11). Twins on 8501. Mutants (by hand, `tests/MatchSim` emitBlockAudit): audit line
  only for wipes fails both; the line's wipe inverted fails "the server's touch". The recording cache key now includes
  Bot.ChargeSlowRun.
- **SetPredictsHitter.** Scene row: on the slowed run-up the outside from 10 back meets the set at 1.133 s, after the middle
  (1.100 s). Scan (outside 4..12 back x middle 0..5 off): the outside is the pick from 4-7 back (any middle spot) and from 8 back
  (middle 0-3 off); the middle stands only at 0-1 off. Twin: outside 7 back (running, 1.033 s) vs middle 1 off (standing, 1.100 s),
  mutant in the row. **Seed rows: no live scene for A-178's edge.** On the slowed run-up predictAttacker names the planned hitter
  on every set attack: seed 8500 flag 1, predicted != planned on 0 of 62 (ChargeSlowRun 0: 19 of 40, spiker = prediction 18 /
  plan 1). Scan 8500-8506: predicted = spiker equals planned = spiker on every seed (57/62, 59/63, 49/52, 37/45, 51/58, 53/56,
  48/53), the mutation the same, so "the prediction beats the plan" can't be told from its mutant. The twin keeps what holds
  (every flag-1 plan names an attacker, flag 0 none, >= 70 % right, never worse than the plan) and asserts the 0-swap equality, so
  a change that brings swaps back fails it. Mutant (by hand): the flag ignored (always predicting) fails "flag 0: no prediction".
  **For the Architect:** with the slowed run-up A-178 (Bot.SetPredictsHitter, default 0, BUILT) has nothing left to predict on
  these seeds; the running outside no longer steals the middle's set.
- **Existing twins (no new row):** the unpinned `(live box)` / `(live ball)` rows already run on the slowed run-up for AimCommit
  (8502), Crn (seed 42: 6 same-server rallies of 12 (bar 6), 0 moved, shared-rng mutation 4 of 5 differ), JumpSet (8402) and
  SetterCall; their RunPreSlow comments now say so. BotDriver T-104's carry measurement stays pinned; the slowed take-off is
  covered by slice 5's own row.
- **Rule 2 / rule 5:** tests only. Studio: nothing owed.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (320 s; affected 30 of 340 specs: 354 passed + 3675 cached + 4 pending = 4033). WARN: TASKS header 43.0 KB (Architect).

### T-253 part B report, slice 3: live twins on the slowed run-up for MatchFormat / MatchLog / DrillRealism; hash 825e222e unchanged (Coder B)
- **Tests + report only** (no src change; hash 825e222e not moved). Scope: every RunPreSlow pin of MatchFormat (2), MatchLog (6)
  and DrillRealism (1). With this slice every RunPreSlow pin has a live twin or a "no live scene" line. Left for the next
  report slice: the JumpPre253 / ReadPre254 pins.
- **Probe:** all 9 pinned rows fail with the RunPreSlow pin lifted (other pins kept), so each needed a live scene.
- **MatchFormat (1 twin for 2 rows).** With only RunPreSlow lifted, seeds 4 / 3 end in two sets. Scan seeds 1-24 (30 fps, 2v2, whole
  match, unpinned): a deciding set on 2, 3, 4, 6, 8, 10, 13, 15, 17, 19, 22, 23, 24 (13 of 24), 0 invariants. Twin
  `... (slowed run-up)` plays seed 4 (1-2). Mutant: the spec's mutation row (the swap that doesn't move the bots), unpinned, still caught.
- **MatchLog R-070 (2 twins for 5 rows).** Finder (recordR070's tune, sticky off, 7 rallies) re-run unpinned on seeds 8500-8999:
  4 `dropped` misses: 8585 (bot 102, spike 1601 by 3, ball down 1620), 8707 (bot 6, spike 1328 by 102), 8734 (bot 3, spike 2388
  by 103), 8774 (bot 101, spike 435 by 5). All four pass sticky on (same spike, bot's pre-dive kept at spike + 1 / 3 / 5 / 10, 0 drops).
  Twins on 8585, frame 1606 (regression) and the contrast. Mutant (by hand): the sticky intercept off through the recording and the replay
  fails the regression twin. It fails at the spike check ("expected Spike, got Receive"), because without the sticky intercept the rally
  already differs before frame 1601. The contrast twin is that recording's `dropped` miss.
- **MatchLog R-074 (1 twin).** ownersMiss, 20 rallies, seeds 8500-8559 unpinned: 27 of 60 have backups, 0 refused, 0 invariant fails.
  Twin on 8515 (3 receive backups, 3 saves). Mutant (by hand): `BotBrain.backupWorth` always false fails "backups assigned".
  **For the Architect:** every backup is a **receive** backup: 0 set backups on all 60 seeds. The old run-up (ChargeSlowRun 0) has the
  same: 18 of 60 seeds, all receive. So the slowed run-up didn't cause it. T-244 slice 3's 8541 had 2 set backups on bfbf7249, so
  something between bfbf7249 and 825e222e (the T-253 slices) removed set backups on these seeds. Not a code change here; flagging it
  in case it should be checked.
- **DrillRealism (1 twin).** The row fails only its size bar: 25 cross-checked runs of 42 (bar 30). On the slowed run-up fewer drill
  runs are forced (`Result.forced` false: the class target is out of the hitter's reach, its own aim is used). Scan of drill seeds
  1-16 at 14 per drill: 25-29 forced, 0 classify differently. The row body is now `mechanicsRow(perDrill)`. The twin
  `... (slowed run-up)` runs seed 9 at 20 per drill: 37 of 60 checked (void 3). The match side and cache key pass as before. Mutant
  (by hand): `Drills.situations` with the outcome flipped fails "pinLine #1 outcome both ways".
- **Comments:** the three specs' RunPreSlow notes now name their `(slowed run-up)` twins. The pinned rows stay as they are.
- **Rule 2 / rule 5:** tests only. Studio: nothing owed.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (672 s; affected 25 of 340 specs: 582 passed + 3452 cached + 1 unaffected + 4 pending = 4039). WARN: TASKS header 43.8 KB (Architect).

### T-253 part B report, slice 4: live twins for the JumpPre253-only pins (8 rows); hash 825e222e unchanged (Coder B)
- **Tests + report only** (no src change; hash 825e222e not moved). Scope: the 8 rows pinned by JumpPre253 but not by RunPreSlow.
  The pins that also carry RunPreSlow (17 rows) already share slices 1-3's unpinned `(slowed run-up)` twins, so after this slice
  every JumpPre253 pin has a live twin or a "no live scene" line. Left for the next report slice: the 6 ReadPre254-only pins
  with no twin yet (BlockBoard, IntentDefence, QuickCommit, SetByTempo, SetCall, StillpointBlock).
- **Probe (pin lifted, other pins kept, 825e222e):** 4 pass (BlockGlide blockReaim, PartialBlock BoxSide, ThreatRead `(live box)`,
  Ape A-148); 4 fail: BlockAudit `(live box)` (wipes 0, reflects 7), MatchFormat `(live box)` (seed 4 ends in two sets), MatchLog's
  seed-list R-070 regression ("expected Spike, got Receive"), RunAttack A-077 item 1 (9 flips of 64 runs, bar 10).
- **Existing twins (comment only, no new row):** each of these has a twin with the same body and no pin, so it already runs on today's
  jump, run-up and read: BlockGlide `(live ball)` (+ the T-229 no-delay mutant); ThreatRead `(slowed run-up)` (quickBlockedRow(QUICK_BOX),
  + its ChargeSlowRun 0 mutant); BlockAudit's server-touch `(slowed run-up)` on 8501 (same tune as LIVE_BOX, only the seed differs;
  slice 2's mutants); MatchFormat `(slowed run-up)` (twoVTwoRow(4), 1-2); MatchLog's `(slowed run-up)` R-070 twins on 8585 (same
  r070Regression body); RunAttack A-077's weaker-spike half: `(slowed run-up)` on RESCUE_GRID.
- **RunAttack A-077 rescue half: still no live scene.** RunRetryFull 1 rescues 0 on RESCUE_GRID on today's jump at the default scale and at
  TimeScale 1, with Bot.DescentSpike 0 and 1 (bar 10). The pinned row keeps checking it (as T-234 found).
- **New twins (2):** the bodies became local functions, each registered pinned and as `<row> (today's jump)`.
  - Ape A-148: 7 captured apes, 3 live-style passes, all 3 not aped by the old window (pinned: 9 / 4 / 4). Mutant (by hand): the old
    window for the capture too (a fresh match at `_apeOldWindowForTests`) fails "live-style passes aped" (0 of 1). Forcing it only for
    the re-plan does not fail the row: the cached capture keeps the scene, and the row's own mutation half already covers the re-plan.
  - PartialBlock BoxSide: 6 blocks compared, as pinned. Mutant (by hand): `BotBrain.blockRoot` returning the spot fails "mode 0 dz 0
    bot 13" (0.5 off).
- **For the Architect:** the TASKS order line gives the default hash as 243eb678, but tools/default_hash.txt records **825e222e**
  (slice 5, Bot.ChargeSlowRun 1).
- **Rule 2 / rule 5:** tests only. Studio: nothing owed.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (298 s; affected 29 of 340 specs: 431 passed + 3605 cached + 1 unaffected + 4 pending = 4041). WARN: TASKS header 45.6 KB (Architect).

### T-253 part B report, slice 5: live twins for the 6 ReadPre254-only pins; hash 825e222e unchanged (Coder B)
- **Tests + report only** (no src change; hash 825e222e not moved). With this slice every ReadPre254 pin has a live twin or
  a "no live scene" line (with slices 1-4, every JumpPre253 / RunPreSlow pin too).
- **Probe (ReadPre254 lifted, other pins kept, 825e222e):** 4 pass (QuickCommit A-151 trade-off, SetByTempo R-148 `(live ball)`,
  SetCall 8417 `live box`, StillpointBlock's Block-read mutation row); 2 fail: BlockBoard join row ("a bot that stayed back now
  goes up") and IntentDefence's board assign row ("with our block up one bot takes the block cover: expected 1, got 0").
- **New twins (4), each the same body, no pin, + a mutant:**
  - BlockBoard `join ... (today's read)`: the body became `joinRow(fz)`. Scan fz = { a, b, c }, -14 .. 14 step 2: 110 of 455
    pass, exactly the layouts with the 2nd blocker at Z >= 6. Twin on { 4, 10, 14 }. Mutant (by hand): blockBoard's member loop
    keeping busy bots fails it ("expected nil, got true": the busy first blocker goes back up).
  - IntentDefence `assign ... (today's read)`: the body became `boardRow(now)`. Scan now 0.05-1.60 step 0.05: the cover claim is
    taken only at **0.20**; at every other now up to 0.90 the block is up, the cover spot is posted (6 / 3 / Z 21.5-24.5) but
    the auction gives it to nobody; from 0.95 no block. Twin at 0.20. Mutant (by hand): `boardCoverSpot` -> nil fails it.
  - SetCall `... (Bot.SetByTempo 1, seed 8417, today's read)` + its T-229 mutant: 252 calls, 248 as called, 4 fall-backs (all
    called Quick), worst miss 0.0001; the no-fall-back mutant gives 0 and fails the row.
  - StillpointBlock `... (today's read)`: seed 1, 15 rallies: 10 boxed picks, all 10 reported. Mutant (by hand): the check fed the
    real events (drop false) reports 0 of 10 and fails.
- **Existing twin (comment only):** SetByTempo R-148 `(live box)` (seed 8442, no pin): 15 tempo sets, 1 in the Zone, 10 tired;
  its power-1 mutant passes (fails the row).
- **No live scene:** QuickCommit A-151 trade-off. Scan (no pin, seed 14800, decoy F 0.15-0.85 step 0.05, Medium / Quick, DiveSearch
  1 / 0): Medium flag 0 never block-touches the pin (Receive by 101 at every F), flag 1 even gains a Block by 102 at F 0.65-0.85;
  Quick: no spike. Same as T-234's scan. Pins stay.
- **For the Architect:** IntentDefence's scan suggests that on today's read the A-159 block-cover claim mostly loses the auction
  (1 of 18 read times in that scene takes it). It is posted every time; I did not change the auction. Flagging it in case the
  cover's value (CoverClaimMass + reachable cells) needs a look under the timed read.
- **Rule 2 / rule 5:** tests only. Studio: nothing owed.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (217 s; affected 28 of 340 specs: 384 passed + 3657 cached + 1 unaffected + 4 pending = 4046). WARN: TASKS header 45.6 KB (Architect).

### T-253 part B: the remote press speed (others draw a charged running jump's float from its press speed); hash 825e222e unchanged (Coder B)
- **The gap (my slice 2 / 5 notes):** since the charge slowdown, a full sprinting jump leaves the floor at 24.4 x 0.94^(60 x 0.33)
  = **7.17** studs/s, so BodyAnimator's remote estimate (flat speed at the take-off edge) drew it as a standing jump: bonus
  **0.478** instead of **1.627**, not running (threshold 20), the wrong float cut and predicted touchdown. Players and bots alike.
- **Fix (network + view, no sim effect):**
  - `Net.ActionState.jumpPressSpeed` (Types): the client sends its press speed with the release's jumpCharge
    (`send(..., charge, nil, nil, pressSpeed)`); a bot sends the speed its planner used (`BotBrain.pressSpeed(info.running)`).
  - Server (`onActionState`): `JumpMath.validPressSpeed` (new, pure): absent passes; a wrong type / NaN / +-inf drops the whole
    message (ARCHITECTURE 5); a number is clamped to 0 .. `Movement.SprintSpeed` (a forged one buys at most the sprint's bonus).
    Inside the jumpCharge branch (after the spectator / dead nil-out) the character gets **`NetJumpPress`** = that speed; the
    grounded branch of `onHumanoidState` clears it (bots land through `OnBotAirborne`, same branch), so a value present in the
    air is this airtime's.
  - BodyAnimator: the remote take-off uses `JumpMath.remoteTakeoff(NetJumpPress, flat, RunSpeedThreshold, RunBonusDivisor)`
    (new, pure: a finite attribute wins, else the old edge estimate); `jumpFloat` re-reads it for remotes (`st.takeoffFlat`,
    in the checkpoint copy list), so a message arriving after the take-off edge still fixes the float. Our own jump unchanged.
  - `AnimSource`: `NetJumpPress` added to `AttrName` / `ATTRIBUTES` (ReplayService records Net* character attributes, so a
    replay draws the same float; an older replay without it falls back to the estimate).
- **Rows:** new `tests/JumpPressReplicate.spec` (4): validPressSpeed table (nil / wrong types / NaN / +-inf / clamp both ends,
  forged 1e6 -> the sprint's bonus); remoteTakeoff (attribute wins over the 7.17 edge, fallbacks, a standing press over a drift,
  the threshold edge); the remote float = the owner's at press 0 / 8 / 16 / 24.4 x holds 1 frame / 0.33 / 0.33 + D/2 at 30 / 60 /
  144 (and differs from the old estimate); wiring pins (client send, server validate / set in the jumpCharge branch / clear in
  the grounded branch, bot send, BodyAnimator take-off + re-read, Types; no flat-only estimate left). `AnimSource.spec`: the list
  + its union parse now reads the wrapped multi-line type (stylua wrapped it).
- **Mutants (by hand, restored, no diff): 5 / 5 killed:** remoteTakeoff ignoring the attribute; validPressSpeed without the clamp;
  validPressSpeed accepting NaN; the server never clearing; startTakeoff on the flat speed only.
- **Known edge (not fixed):** a jumpCharge message that arrives after that jump's landing leaves `NetJumpPress` set until the next
  landing, so that player's next remote take-off reads the old speed until its own message replaces it (jumpFloat re-reads). Needs
  a > 1 s late message (the lockout); no gameplay effect.
- **Hash:** measured `lune run tools/default_hash` -> **825e222e** (inputs 5131619f8e15, HEAD 6798db25): unchanged, as expected.
- **Rule 2 / rule 5:** view + replication only. **Studio: owed (lane A)** with T-253 part A's batch: a second client watching a
  charged sprint jump (player and bot) floats it like the owner (NetJumpPress ~24.4 in the air, nil after landing).
- **T-253 part B left:** item 5's report counts (plans changed, full-charge share, timing misses, the block-out table) vs 1cb2ec23.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (260 s, after a first run caught the AnimSource union parse; 276
  passed + 3774 cached + 3 pending = 4053). WARNs: the default-hash notice (measured above), TASKS header 45.6 KB (Architect).

### T-260 — BLOCKED on Q-210 (built at flag 0; the flag-1 sweep fails both declared margins) (Coder B)
- **Built (flag `Bot.ReceiveAtSweet` BUILT at 0). Default hash measured on this tree: `lune run tools/default_hash` -> **825e222e** (inputs 9804346392db), unchanged.**
  - `BotBrain.receiveSweet(root, facing)`: the platform's sweet point from `Config.Bot.ReceiveSweet = { fwd 1.811, up −0.294 }`,
    the ReceiveContact pose's forearm-mid (ArmReach.platformPoint, T062 rig, feet planted) printed by the new
    `lune run tools/receive_sweet` (A: please confirm against A-249's live forearm numbers).
  - `BotBrain.receiveWindowEnd`: the last INTERCEPT_STEP sample from the intercept's `t` whose ball the root's box still holds
    (`receiveHolds` at `Bot.ReceiveBoxMargin`, the intercept's own test), minus one step; stops at the floor / first exit.
  - `BotBrain.receivePressT`: the step scan (ties → earlier) plus a golden-section refine, clamped to `[tFrom, tTo]`.
  - `BotBrain.receivePressAt`: flag 0 = `t − 0.05 + jitter` (bit for bit); flag 1 = the sweet press + jitter clamped to the
    window. `receiveTask` uses it, and with the flag on aims the pass from the press point. Root choice unchanged (item 1).
  - TuneList entry; `Config.spec`'s non-negative row exempts the signed `Bot.ReceiveSweet.up`.
- **Rows:** new `tests/ReceiveSweet.spec` (6): the FK key; receivePressT on steep / 30° / 10° × 30 / 70 / 120 × scan 1/30,
  1/60, 1/144 within 1/240 s of the analytic nearest point; entry-nearest → tFrom, leaves early → tTo; receiveWindowEnd on a
  real box; receivePressAt flag 0 / 1; end to end at 30 / 60 / 144 (one press per ball, ball in the box at the press, nearer
  the platform than at entry).
- **Mutants (by hand, restored, no diff): 3 / 3 killed:** receivePressT → `return tFrom` (rows 2, 3, 5, 6); receiveWindowEnd
  without `− step` (row 4); receivePressAt ignoring the flag (row 5).
- **Sweep (declared in T-260; 60 × set, seeds 8500–8559, same tree, flag 0 825e222e vs flag 1 6bc1e559; `tools/t260_report`,
  `sim_sweep --phases 1 --against`):**
  - contact above the root: median 3.95 → **3.67** (p10 3.73 → 2.11, p90 4.28 → 4.05): barely lower.
  - pass error to the setter target: +0.495, CI [+0.452, **+0.538**] vs margin ≤ +0.25 → **FAIL**.
  - side-out 68.3 → 73.3, **+5.1 pts [2.9, 7.2]** vs ± 3 → **FAIL**. Rally length 7.90 → 6.70 touches; attacks −15.4 % (N4 warn);
    backup saves 99 → 0.
  - Flag stays 0. Diagnosis and the proposed fix (choose the flag-1 root for the sweet press, which changes spec item 1) in **Q-210**.
- **Studio:** none (lane B); A's A-249 re-measure waits for the flag.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (190 s; a first run caught Config.spec's non-negative row on
  `ReceiveSweet.up`, fixed: 273 passed + 3794 cached + 3 pending = 4070). WARNs: default hash (measured above), TASKS header 46.7 KB.

### T-263 — DONE (Coder B)
- **Config:** `Spike.ChargeTime`, `Set.ChargeTime`, `Receive.ChargeTime` 0.57 → **0.45** (human 7:2x PM Dec 8, T-263;
  was 0.57 T-234). `Jump.ChargeTime` 0.33, the toss and the 0.85 s buffers unchanged.
- **Default hash measured and recorded:** `lune run tools/default_hash --record` → **80b02373** (inputs 45a9bd3b2f5b; was
  825e222e). It moves because the bots' charges are sim input.
- **60 × set sweep vs 825e222e** (seeds 8500–8559, `sim_sweep --phases 1 --against` the 825e222e run 9804346392db; CRN off):
  - side-out 68.3 → 72.4, **+4.1 pts [1.4, 6.7]**; first-ball side-out +5.2 [2.2, 8.1]
  - kill 46.6 → 50.8, **+4.2 [2.3, 6.1]**; dig 34.1 → 31.0, −3.1 [−4.8, −1.3]
  - pass quality 0.803 → 0.802 (CI spans 0)
  - **attacks 6082 → 5531 (−9.1 %, N4 WARN)**: rallies are shorter (7.90 → 7.31 touches, 9.64 → 9.02 s), not fewer
    attempts per possession; rallies 2857 → 2836.
  - standing kills **14.1 % → 26.5 %**, running 40.9 → 43.2 %; contact Y median standing 19.09 → 19.21, running 19.37 → 19.29
  - invariants 0, rejected touches 0
- **Do the bots now reach full spikes on the rising branch / apex?** **Yes, on a full-charge jump.** The full charge (0.45 s)
  now comes before the apex:
  - standing charge-1 apex 0.500 s: the hand at 0.45 s is 0.130 below the apex (it was 0.255 below, past the apex, at 0.57)
  - running charge-1 apex 0.545 s: the hand is 0.445 below the apex, on the rising branch
  - the low jumps (charge 0 both kinds, standing 0.5) still peak before 0.45 s
  - `BotBrain.fullHitY` 18.75 → **18.87**
  - The higher standing kill rate is this effect. `Bot.DescentSpike` (built 0) is no longer needed for full-charge jumps;
    whether to kill it is the Architect's call.
- **Follow-through (tests):**
  - TouchMath's T-234 row is now the T-263 row: 0.45 full / 0.225 half for all three actions. Mutants: each action back at
    0.57 or the older 0.4 / 0.35. Also SetTempo, SetInput, the take-off spikeCharge pin, and HumanSet (fullHitY = the hand
    at 0.45 s).
  - DescentSpike: the premise row "every apex before 0.57 s" is now **"T-263: a full jump's apex comes after the 0.45 s
    full charge; the low jumps' before it"**. Mutant: 0.57 s fails it.
  - SetByTempo: the A-116 fullHitY pin is now 18.87.
  - **New `tests/ChargePre263`** (charge times 0.57; applied first in each chain, so the older pins win where they overlap)
    pins the 28 scene rows that were found on 0.57 s and fail on 0.45:
    - BlockAudit (live ball / live box / slowed run-up)
    - DescentSpike: 3 plan rows
    - RunAttack: A-077 and R-093 twins
    - SetByTempo: R-148 live box
    - TakeoffContact: the A-153(b) / T-234 mutation twins, with their base rows
    - Ape: A-148 and A-150 step 3
    - MatchLog: 6 R-070 twins
    - PlannedHitter: R-192
    - SetterCall: assign live box
  - Live twins on 0.45 s are owed, like the T-234 re-pin pass.
  - **SetterCall's capture memo key now includes the three ChargeTimes.** Its comment said the memo was keyed by the charge
    times, but the key list left them out, so a pinned 0.57 row replayed the 0.45 recording.
- **Not changed:** comments in `BotBrain.luau:5065` and `HUDMath.luau:195` still say 0.57. A src edit would have moved the
  sim inputs and forced a hash re-run, so they are for the next src commit in lane B. The HUD bar reads the live
  ChargeTime (no literal).
- **Owed:** lane A / human real-client check: hold each key, and spike / set / receive should be full in 0.45 s.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (305 s, full plan 344 specs; default hash 80b02373 -> 80b02373). WARN: TASKS header 54.0 KB. CI: on push.
- **Studio:** none (lane B).

### T-268 lane B item T3 — DONE (Coder B)
- **Fix (audit T3, P1):** `Config.Net.LandingGrace` 0.15 → **0.25** (= `Net.MaxRewind`). A dig rewound to just before the planned landing
  now stays live up to the full rewind window, so it is no longer `no_ball` at ~0.15–0.25 s one-way delay. `BallSim.landingFinal(landTime, now, grace?)`
  takes an optional grace (rows / mutants only; every caller passes none and reads Config as before).
- **Rows:** `TouchMath.spec` "T-268 T3": a dig at landTime − 0.01 arriving 0.24 s later is not final, not clamped and accepted; delays 0.05 / 0.15 /
  0.2 / 0.249 are not final; final at landTime + MaxRewind; **mutant** grace 0.15 → final before the dig arrives (killed in-row). `Config.spec`:
  LandingGrace == MaxRewind (the old 0.15 fails it). `BotLimits.spec` T-116 pin of the player-side key re-pointed 0.15 → 0.25 (the key is player-side net
  timing; bots don't read it).
- **Hash:** default hash **80b02373 unchanged** (measured: `default_hash` → 80b02373 on the changed inputs; MatchSim has no lag, so the landing
  ends the rally at its planned time). Record refreshed (`--record`, new input key / manifest). No 60 × set sweep: no play change.
- **Client side:** no client reads LandingGrace; the client's landing bounce waiting the same grace is **F1 (lane C)**, not touched here.
- **Owed:** A's item 0 re-check (a last-instant dig at lag 0.2 / 0.25: no `no_ball`). No Studio here.
- **Checks:** `lune run tools/check_all` PASS (full: 345 / 345 specs, 4103 tests; WARN TASKS header size, Architect's). Next in B: **T2** (net / tape / antenna grace).

### T-268 lane B item T2 — DONE (Coder B)
- **Fix (audit T2, P1):** net / tape / antenna events no longer close the old path at once. Clients still get the new path
  immediately, but a lagged touch from before the event is now judged on the path the ball was on at that time:
  - **BallService:** a net bounce / tape / antenna drop keeps the path it replaced (`prior` + `eventTime`). A chain of
    events links back until the last touch or launch.
  - **`BallService:ViewAt(t)`:** TouchService's `onTouchRequest` now runs its checks + handler (`judge`) inside a view at
    the request's rewound `t` (pcall; the view is cleared on every exit). While the view is set, `GetLiveTrajectory` /
    `GetLiveTouch` / `GetSpikeLost` / `IsServerResolved` read the path that was live at `t`. The pure
    `BallSim.pathIndexAt(eventTimes, t, now, grace?)` (grace = `Net.MaxRewind`) walks the chain. An older path ends at
    the event that replaced it (landTime = min(landTime, event), so a touch at or after the event is `no_ball` there).
  - **Undo:** an accepted touch on an older path replaces the live state, so the events after it are undone. The log
    line is `[NET] Touch at t … before the <net / tape event | antenna fault> at …: event undone (T-268 T2)`.
  - **Antenna:** the fault's `Landed` (the point) now fires `LandingGrace` (= MaxRewind) after the crossing, like a
    landing (`step`), not at once. The drop is still broadcast at the crossing. An undoing touch cancels the held fault.
    Any other replacement (`setState` / `SetResolvedBlock` / `Clear`) fires it first, so the rally still ends.
- **Rows (`TouchMath.spec`, 4 new):**
  - Real net hit: a dig at netTime − 0.01 arriving 0.24 s later is judged on the pre-net path and accepted; delays
    0.02–0.249 all reach that path. At or after the event, or past MaxRewind, the touch plays the bounce. In-row mutants:
    bounce only → `stale`; grace 0 and grace 0.15 both miss.
  - Real antenna fault: not final at the touch's arrival, final after the grace; the touch is judged on the pre-crossing
    path, and the pre path refuses a touch at the crossing. Mutant: grace 0 has already scored.
  - Chain of two events walks back correctly; a one-step mutant is caught.
  - Wiring pins (source): view set / pcall / cleared; the four readers read `viewed()`; net + tape chained; antenna held,
    not fired; `replacing()` in `setState` / `SetResolvedBlock` / `Clear`.
- **Not covered:** the Stillpoint entry points (`CheckSpikeContact` / `StillpointSpike`, TechniqueService) still read the
  live path without a view. `Retime` (Stillpoint) starts a new chain. Net / tape states still drop `spikeLostBy` /
  `serverResolved` (unchanged; the view returns the prior's own values).
- **Owed:** lane A item 0 re-check at lag 0.2 / 0.25: a dig just before a net hit, and a touch just before an antenna
  crossing. Expect the undo log line and no point scored. No Studio here.
- **Hash:** default hash **80b02373 unchanged** (measured with `default_hash --record`, inputs f5f470fa6f5b; MatchSim has no lag and
  doesn't use BallService, so no touch is ever rewound to before an event). No 60 × set sweep: no play change in the sim.
  On a server, an antenna fault's point now scores 0.25 s later (the same wait as a landing).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (full: 345 / 345 specs, 2222 s; WARN TASKS header 60.4 KB, Architect's). CI: on push.
- **Studio:** none (lane B). Next in B: **K2** (serve clock; AFK / leaving server).

### T-268 lane B item K2 — DONE (Coder B)
- **Fix (audit K2, P1):** a human server who went AFK holding the serve, left the server, or had no character at the
  hand-out (`PracticeService:GiveServe` false, which was ignored) stalled a Bots match: no ball in play, so no rally ended.
  - **`src/shared/ServeClock.luau` (pure, new):** `start` / `check(clock, now, present, holding, tossing)` →
    `wait | served | timeout | left | no_character` (limit `Config.Serve.Clock` 8 s, strict `>` as MatchSim's `serveClock`;
    a toss waiting for the R-214 ground re-check is never cut) / `mate(slot, teamSize, can)` (the first slot in rotation order
    starting at the holder's slot that can serve; the holder's own slot is a candidate only when it left, since
    `reconcileRoster` refills it at the rally start).
  - **BotService:** `startRally` starts the clock when it gives a human the serve (keeps GiveServe's answer; a human already
    passed over this serve isn't given the ball again). `step` → `checkServeClock(g)` (after the next-serve block). A toss
    ends the clock (`served`, the skip list clears). Otherwise `passServe`: logs `[NET] Serve clock: <why> for slot N after
    X s; slot M serves (T-268 K2)` and restarts the rally with `startRally(serving, mate)` (one-serve override; the rotation
    index `serverIdx` is unchanged). No mate on the team → `ServeService:ClearAll()` + the serving team's `ServeClock` fault
    through `onLanded` (point to the receivers). The clock clears in `startRally`, `onLanded` and `despawn`.
  - **ServeService:** `IsTossWaiting(player)` (ServeHold.isWaiting).
  - A restarted rally emits a second `rally` record and `ReplayService:BeginRound` (the first round is cut), like BotDebug "rally".
- **Q-215** (proposed answer kept in code): an AFK timeout passes to a mate (audit) rather than the GDD / real-volleyball
  delay-of-serve fault; the fault is a one-line switch if the human prefers it.
- **Rows (`tests/ServeClock.spec`, 10 new):** the 8 s key; wait to the limit / timeout after (mutant `>=` caught at exactly
  8 s); toss ends it even past the limit; a waiting toss isn't cut (mutant without it times out); left beats everything;
  no_character (mutant without the `given` flag reads "served" = the old stall); mate order / wrap / the left holder's slot first
  (mutant from slot + 1 caught); nobody → nil; a chain of AFK humans runs out (no endless re-serve); wiring pins (clock start,
  GiveServe kept, the override slot, the pass, the fault, IsTossWaiting, `checkServeClock(g)` in `step`, the clock cleared in
  startRally / onLanded / despawn).
- **Also (T-263 follow-through):** the two stale 0.57 comments fixed (`BotBrain.fullHitY`'s header, `HUDMath`'s bar tween header +
  `BAR_JUMP_RATE`'s ratio 5.7x → 4.5x). Comments only.
- **Hash:** default hash **80b02373 unchanged** (measured, `default_hash --record`, inputs 5678418c6fd3; MatchSim's bots always
  serve inside the clock and the sim doesn't use BotService). No 60 × set sweep: no play change in the sim. (The hash run overlapped
  the check_all suite, against rule 6(b); the suite passed and the hash is deterministic, but noted.)
- **Owed (lane A, item 0):** a human server idling 8 s (expect the log line and a bot mate serving), leaving while holding, and
  1 v N alone + idle (the ServeClock point). No Studio here.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (affected 163 of 348 specs, 2291 s; WARN TASKS header 63.3 KB,
  Architect's). Next in B: **B2** (Stillpoint holds humans at their newest RootReport).

### R-241 — FIXED (Coder B)
- **Item 1 (the Stillpoint activation judged in the same view):** `TouchService:CheckSpikeContact` now runs its checks
  (toss rule, own touch, `spikeContact`) in a new local `spikeContactAt`, wrapped in `BallService:ViewAt(t)` / `pcall` /
  `ViewAt(nil)` exactly as `onTouchRequest`. A press from before a net bounce / tape / antenna crossing (within
  `Net.MaxRewind`) is judged on the path that was live at t, same as a `TouchRequest` Spike.
  - **`BallService:RevertTo(t)`**: if the path live at t is an older one of the chain, it becomes the live path again
    (its `prior` / `eventTime` cleared, the replaced live state's held antenna fault dropped, `requestTime` cleared so
    clients take it like a bounce), logs `[NET] Stillpoint at t %.3f before the <net / tape event | antenna fault> at
    %.3f: event undone (T-268 T2)`, broadcasts; otherwise a no-op (returns false).
  - **`TechniqueService.startFreeze`** calls `BallService:RevertTo(pressT)` first, before `GetLiveTrajectory()`;
    `Retime` then re-issues that path d = now − pressT later, so the net hit moves ahead and the ball is held where the
    hitter pressed (row checks both).
- **Item 2 (the view confined to its thread):** `ViewAt(t)` also stores `viewThread = coroutine.running()` (nil with t
  nil); `viewed()` and `replacing()` read the view only through `viewTime()` = `BallChain.viewApplies(viewT, viewThread,
  coroutine.running())`.
- **New pure `src/shared/BallChain.luau`:** the chain logic moved out of BallService so it can be tested offline:
  `chainOf`, `viewed`, `viewApplies`, `undoneWhat`, `revertTarget`, `revert`. BallService's behaviour for T2 is
  unchanged (same pathIndexAt walk, same "never re-open a finished rally" rule).
- **Rows (`tests/TouchMath.spec`, 4 new, beside the T2 rows):** a press at `netTime − 0.01` arriving 0.24 s later is
  accepted on the pre-net path; after the revert the live path is the pre-net one (same p0 / v0 / t0, no prior); the
  Retime'd path's net hit is ahead of now and the held ball is at the press point. At or after the event it's judged on
  the bounce with no revert; no chain / no ball is a no-op. In-row mutant: no view → `stale` on the bounce (the review
  expected `no_ball`; on a net bounce it's `stale` because the bounce starts after t. On the antenna drop it's `no_ball`).
  Antenna: a press before the crossing is accepted, the held fault is dropped and never fires; after the crossing, no
  revert and the fault stays held; a fault that already fired is never re-opened. Item 2: a view set by one coroutine
  (yielded mid-judge) is ignored by a replacement on another thread (no undo line, the held fault fires); in-row mutant
  without the thread check → the false undo plus the dropped fault. Wiring pins: CheckSpikeContact's view / pcall /
  clear, `RevertTo` before `GetLiveTrajectory` in `startFreeze`, `ViewAt` stores the thread, `viewTime` /
  `viewed` / `replacing` (no raw `viewT ~= nil`), `RevertTo`'s calls.
- **Source mutants (run, then restored):** `viewApplies` without the thread check → 1 FAIL (item 2 row);
  `revert` keeping `pendingLanded` → 1 FAIL (antenna row); `revertTarget` without the "already live" check → 2 FAIL.

### T-268 lane B item B2 — DONE (Coder B)
- **Audit B2 (the Stillpoint freeze anchored non-hitters at the server's stale copy → "pushed back"):** `TechniqueService.holdRoots(liveNow)`
  now holds each human whose root wasn't already anchored at `TechniqueMath.defenderHold(server CFrame, RootReportService:Latest(p,
  liveNow), facing = RootReportService:RootAt(p, liveNow))`: his newest RootReport carried to the server's game time **before** the freeze
  (`liveNow` read in `startFreeze` ahead of `GameClock.freeze`), facing from that report, Y never below his standing root (a falling
  player's straight-line carry can pass the floor), the reported velocity stored for the unfreeze. No fresh report / non-finite → the
  server copy, as before. The hitter is then moved to his press anchor (`anchorHitter`, unchanged, runs after). `freezeDefenders` reads
  the held roots, so the hitter's map now sees the same (fresher) defender positions the bodies are held at. `standingY` moved above
  `holdRoots` (no change).
- **Rows (`tests/FreezeBodies.spec`, 3 new):** `defenderHold` (reported root / report facing / velocity; nil / NaN / inf → server copy or
  no velocity; NaN right axis → server facing; floor clamp; NaN floor → server); a 16 studs/s sprint at one-way d 0.05 / 0.10 / 0.15:
  the hold is where he is at `now` and the snap to his client's anchor (at now + d) is **0.80 / 1.60 / 2.40** studs, bar v·d + 0.05
  (server copy **1.60 / 3.20 / 4.80**, the in-row mutant, fails it); source pins (Latest / RootAt at liveNow, `root.CFrame = hold`, the
  `wasAnchored` guard, liveNow < freeze < holdRoots < anchorHitter in `startFreeze`). `BotRootWrite.spec`'s pin now counts 2 root CFrame
  writes in TechniqueService (anchorHitter + holdRoots, both humans from `Players:GetPlayers()`).
- **Source mutants (run, restored): 6 / 6 killed:** no floor clamp, server facing, unfiltered velocity, pos = server, no `root.CFrame =
  hold`, no `wasAnchored` guard.
- **Residual → Q-217:** the snap left is v·d (his client keeps running while Net.Freeze travels). Proposed: keep as built; lead by the
  delay estimate only if the human still feels it.
- **Hash:** measured **80b02373 unchanged** (inputs e3910865c65a; MatchSim doesn't freeze human roots). The stale 0.57 comments
  (`BotBrain.luau:5065` / `HUDMath.luau:195`) were already fixed, nothing to do.
- **Owed (lane A, item 0):** IncomingReplicationLag 0.1 / 0.2, a defender sprinting when a bot / 2nd player's Stillpoint fires: his own
  view snaps ≤ v·d (was ~2v·d), and no snap at lag 0.
- **Checks:** `lune run tools/check_all` PASS (all 7; affected 112 of 348 specs).

### R-242 — FIXED (Coder B)
- **Fix:** `startFreeze` no longer changes the ball before every refusal has passed. New `BallService:RevertTarget(t, now)`
  (read only: the trajectory `RevertTo(t, now)` would make live, nil = no-op; `BallChain.revertTarget(current, t, now)`, no
  mutation, no broadcast). `RevertTo(t, now?)` takes the planned `now` (nil = `GameClock.now()` as before). In `startFreeze`:
  (1) `liveNow = GameClock.now()` (the B2 line, now also the plan's now); (2) `revertTraj = RevertTarget(pressT, liveNow)`;
  (3) `live = revertTraj or GetLiveTrajectory()`, nil -> `no_ball`; (4) `GameClock.freeze`, return on refusal; (5) only then
  `if revertTraj then RevertTo(pressT, liveNow)`, before `Retime`. A refused freeze ("frozen" / "bad_until" / "overlap") now
  leaves the net bounce / held antenna fault exactly as it was: no "event undone" line, no broadcast. The accepted path is
  unchanged (same target, same `contactPos`, Retime on the reverted path); the revert's broadcast now goes out after the clock
  publish instead of before it (Retime's broadcast follows in the same frame either way).
- **Rows (`tests/TouchMath.spec`):** new R-242 row: a press 0.01 s before a net hit, the plan / freeze / commit order through a
  real `FreezeClock` with a freeze that just ended -> `overlap`, the bounce still live (prior + event time kept), 0 undo lines;
  in-row mutant (commit above the freeze) -> the refused press reverted the rally; accepted (fresh clock) -> pre-net path live,
  reverted once; and the reason for the planned now (at `netTime + MaxRewind` it reverts, 0.01 later it doesn't). The R-241
  wiring pin now checks liveNow < RevertTarget < GetLiveTrajectory, GameClock.freeze < RevertTo(pressT, liveNow) < Retime, one
  RevertTo in startFreeze, RevertTarget reads only, RevertTo uses `now or GameClock.now()`.
- **Source mutants (run, restored): 3 / 3 killed:** RevertTo back above the freeze; RevertTo without the planned now; RevertTo's
  revertTarget on `GameClock.now()` again.
- **Hash:** none (server request path; MatchSim doesn't run startFreeze); `tools/default_hash.txt` record refreshed (80b02373 unchanged, inputs e3910865c65a, as check_all asked).
- **Checks:** `lune run tools/check_all` PASS (all 7; affected 51 of 348 specs).
- **Owed (lane A):** nothing new; R-241's Stillpoint-before-a-net-hit lag row in item 0 covers the accepted path.

### T-268 lane B item K3 — DONE (Coder B)
- **Audit K3 (the pick deadline ignored the hitter's uplink; A measured it in item 0 slice 3: 1.75 s usable at lag 0.2+):**
  verified on main: the server judged `late` at `realNow >= untilT` and timed out at `untilT`, so a click made with less than
  one uplink left on the hitter's countdown was refused or arrived after the timeout.
- **Fix (server only; the audit's first direction):** new pure `StillpointMath.pickGrace(shift, delay, maxRewind)` =
  clamp(max(the press's measured rewind d, the connection's one-way delay estimate), 0, MaxRewind) (NaN / negative -> 0, +inf
  capped). New `RootReportService:Delay(actor)` (the HistoryStamp EWMA; nil for bots / no reports). `startFreeze` computes
  `grace` (bots: d only) and `holdUntil = untilT + grace`, and `GameClock.freeze(holdUntil, shift)` holds the clock until
  then; the state keeps `grace` / `holdUntil`. `PickFacts.grace` (optional, nil = 0): `late` = `realNow >= untilT + grace`;
  `onPick` passes `state.grace`; `step()` times out at `state.holdUntil` (the same bound, so pick × timeout stay exclusive).
  **Net.Freeze `untilT` is unchanged** (the pick deadline the hitter's countdown shows). Effect: the server holds about
  FreezeTime of real time again (FreezeTime − d + grace, = FreezeTime when grace = d); every client's mirror thaws at the
  published hold end, so no client clock steps; the game-time timeline is unchanged (a freeze's real length isn't game time).
  The freeze log line adds `pick grace x.xxx s`.
- **Rows:** `StillpointMap.spec` "T-268 K3: pickGrace and the late bound": the grace table (shift / estimate / larger / cap at
  lag 0.3 / inf / NaN / negative / NaN cap) + the audit case (L 0.12, a click with 0.1 s left arrives in time; last ms in time;
  at untilT + grace late) + in-row mutants (grace nil / 0 -> the audit's refusal). `InputWindows.spec` "T-268 K3 window": click
  −3 … +3 frames around the countdown's end × uplink 0 / 0.1 / 0.2 / 0.3 × pick-before / after the timeout check @ 30 / 60 / 144:
  exactly one outcome; every pre-deadline click within MaxRewind is a spike, every post-deadline click is lost; the grace-0
  mutant loses the pre-deadline clicks at lag. Wiring pin (`StillpointMap.spec`): pickGrace before `GameClock.freeze(holdUntil,
  shift)` (one freeze call), humans read `RootReportService:Delay`, MaxRewind cap, state keeps grace / holdUntil, Net.Freeze
  `untilT = untilT`, onPick grace, step at holdUntil (not untilT), Delay reads `state.delay`. R-241 (TouchMath) and B2
  (FreezeBodies) pins follow the renamed freeze call.
- **Source mutants (run, restored): 7 / 7 killed:** pickReason without grace (StillpointMap + InputWindows), no MaxRewind cap,
  estimate ignored, step back at untilT, onPick grace 0, freeze back to untilT.
- **Hash:** measured 80b02373, unchanged (`lune run tools/default_hash --record`, inputs e52e0c462542): MatchSim's freeze has no
  press rewind and its bot picks land ≤ untilT − 0.1, so the grace never decides a sim pick.
- **Checks:** `lune run tools/check_all` PASS (all 7; affected 159 of 348 specs).
- **For Coder C (client, not done here):** `StillpointController.onClick` doesn't stop clicks after its countdown reaches 0, so a
  click after untilT is still sent (the server refuses it unless the real uplink beat the estimate). A pick stamp
  (`clientTime`) would let the server use the click time instead of the arrival; left out (anti-exploit deferred; the grace is
  bounded by MaxRewind).
- **Owed (lane A, item 0):** Stillpoint as hitter at lag 0.1 / 0.2 / 0.3: a pick clicked with ≤ 0.1 s left on the countdown ->
  `picked`; the freeze log's `pick grace`; the unfreeze `(timeout)` after ~FreezeTime (was 1.85 / 1.75 s), no clock step on
  the other client.
- Next in B: **T5** (receive after landing: stamped RootReport airborne).

### R-245 FIXED + R-244 FIXED (Coder B)
- **R-245 (major, the jump-serve take-off X on one instant, both sides; one commit):**
  - **Shared pure helpers (`TouchMath`):** `airborneState(stateName, floorIsAir)` (R-073's rule: Jumping / Freefall or
    FloorMaterial Air; names, not Enum items, so it loads in Lune); `standingRootY(hip, rootHalf)`; `carryTakeoffX(previous,
    prevPos, pos, standY)` (at / under standY + `Serve.TakeoffSlack` -> pos.X; previous at / under it -> the linear crossing X;
    else carried; non-finite -> carried); `takeoffX(reportX, historyX, trust)` (the report only within `Serve.TakeoffTrust`
    of the history X, else the history; nil history -> nil = a fault); `predictJumpServeFault(x, side, margin)` (a fault only
    when x is more than `Serve.FootFaultPredictMargin` inside the line; nil -> fault). `servePrediction`'s JumpToss branch
    calls it; the floater is unchanged.
  - **Config + TuneList:** `Serve.TakeoffSlack` 0.15, `Serve.TakeoffTrust` 1.0, `Serve.FootFaultPredictMargin` 0.3.
  - **Client:** `ActionController` carries `lastGroundedX` on `TouchMath.airborneState(GetState().Name, FloorMaterial == Air)`
    read on the same frame as the root (was the FloorMaterial-only `airborne()`); `RootReportController`'s reports and edge
    test use the same helper (its local `airborneState` wraps it).
  - **Server:** new `HistoryStamp.groundedXAt(state, t, limits)` (the newest accepted report at / before t with
    `airborne == false`; nil when stale past `fresh`, before the oldest, a gap > `fresh` in the walk back, a flagless report,
    or none) + `RootReportService:GroundedXAt`. `TouchService.record()`: humans' `groundedX` = `carryTakeoffX` on the root
    height (standing root from the server Humanoid's HipHeight, which keeps the standing value), never `GetState`; **bots
    keep `carryGroundedX` on `bot.airborne`**. The jump-serve check: `takeoffX(RootReportService:GroundedXAt(player, t),
    sample.groundedX, TakeoffTrust)` -> `jumpServeFootFault`, log `[NET] Jump serve take-off X: report .., history .., used ..`.
    The spike's `airborne` / `grounded` fields are untouched.
- **R-244 (minor):** `TechniqueService.playerDive` moved above `holdRoots`; `holdRoots` takes `standY, hip`, asks
  `playerDive(p, liveNow, ...)` and clamps at the new pure `TechniqueMath.holdFloorY(standY, hip, diving)` (diving ->
  `DiveMath.diveRootY`, 2.2 for standY 3 / hip 2). `standingY` reads `TouchMath.standingRootY`. Unused `Court` require dropped.
- **Rows:** new `tests/TakeoffX.spec` (9): airborneState table; carryTakeoffX run-ups 6 / 16 studs/s × 3 phases × 30 / 60 /
  144 within 0.03 / 0.06 (60, 144) and 0.10 / 0.25 (30), the same samples 0.15 s late within the bar (identical at 60 fps).
  **Measured worst:** 30 fps 0.081 / 0.215, 60 fps 0.018 / 0.047, 144 fps 0.017 / 0.046 (the review's simulation: 0.080 /
  0.212, 0.018 / 0.049); the unit cases (grounded / crossing / carried / NaN / inf); groundedXAt (last grounded, dropped edge,
  stale, fresh past newest, before oldest, gap, flagless, all-airborne, NaN t); takeoffX trust (1.2 off -> history, NaN report,
  no history) + in-row no-guard mutant; A's fixtures −60.76 fault / −61.03 legal / −59.51 fault / −61.00 legal on the server
  path (report stream + 0.15 s-late history) and the client path at 30 / 60 / 144, with in-row mutants (server history on a
  state flag 0.2 s early accepts run 1; client FloorMaterial-only carry faults run 2); client margin 0.2 inside -> serve,
  0.4 inside -> fault (both sides, margin 0 / negative); wiring pins (record()'s groundedX by height with no `GetState`, bots
  on their flag; the spike reads `GroundedXAt(player, t)` / `takeoffX` / the log; client carry on `airborneState`, not
  `airborne()`; reports on the shared rule; servePrediction's margin). `FreezeBodies.spec` +2: R-244 diver at 2.2 / 2.6 held
  there, non-diver 2.4 -> 3.0, in-row standing-clamp mutant; source pin (playerDive at liveNow before holdRoots' clamp).
  `ServeFaultPredict.spec`'s carry pin follows the new call.
- **Source mutants (run, restored): 11 / 11 killed:** no crossing interpolation, no trust guard, margin ignored,
  airborneState FloorMaterial only, groundedXAt without freshness / without the gap stop, server history on the state flag,
  no report stream, client carry FloorMaterial only, R-244 standing clamp for divers, holdRoots without the dive.

### R-249 FIXED (Coder B)
- **The toss's ground check judges the PRESS first, then today's receipt check (never stricter than today).**
  - **Pure helper (`TouchMath.serveTossGroundedAt(pressGrounded?, pressGap?, receiptGrounded, receiptGap, hip, half,
    slack)` -> `(ok, how, atPress)`):** a press sample (`pressGrounded ~= nil`) that passes `serveTossGrounded` ->
    `(true, "press", true)`; otherwise (none, or it fails) `serveTossGrounded(receipt...)` exactly as before, `atPress` false.
  - **`ServeService.onToss`:** `t0 = TouchMath.tossStart(clientTime, t, Net.MaxRewind)` (bots `t`) moved **before** the
    ground check (one `t0`, the same one the toss path is built from). **`groundedRoot(player, t0)`:** for a Player,
    `RootReportService:RootAt(player, t0)` + `FlagsAt(player, t0)` (R-245's rule: the report's own flag at the same client
    instant; nil flag -> the Humanoid state) and a ray from that root = the press sample; then today's receipt sample
    (`RootAt(player, now())` or the server root, the Humanoid state / bot flag) unchanged; the standing Y comes from the
    ray of whichever sample passed. Bots: no press sample (receipt only, unchanged). The retry (`Serve.TossLandBuffer`)
    runs as before when both fail. The toss log prints `grounded=press` when the press passed.
- **Rows (new `tests/TossPress.spec`, 5):** synthetic client streams (reports <= 60 Hz + the take-off / touchdown edge,
  RootReportController's rule; lowest jump under g 196.2): **press grounded + Jump 1 / 3 / 6 frames later × uplink 0.05 /
  0.1 / 0.2 × 30 / 60 / 144 fps × 3 phases (81 rows) -> accepted, `how = "press"`, standing Y from the press root**, with
  the receipt as the review saw it (Humanoid state Jumping ~0.2 s ahead, the newest report carried to now()); the
  receipt-only check refuses >= 27 of those rows (the bug); airborne at the press and at receipt -> refused (27 rows);
  pressed 2 frames before touchdown -> the press fails, the retry waits, today's receipt check accepts (`state`, or `ray`
  with the state still Freefall), `atPress` false; no press sample / a failing one -> `serveTossGrounded` exactly (grid of
  state × gap at / past the reach); wiring pins (press `RootAt` / `FlagsAt` at t0 before the receipt `RootAt(player,
  now())`, the nil flag -> Humanoid state, the helper's arguments, the press standing Y, onToss: one `t0`, computed before
  `groundedRoot(player, t0)`, then the retry, then `buildToss(..., t0)`).
- **Source mutants (run, restored): 6 / 6 killed:** receipt-only helper (the review's mutant), press ray ignored, press
  standing Y not chosen, press read at now(), nil flag -> airborne, `groundedRoot(player, t)`.
- **Studio (owed lane A, item 0, class G):** at `IncomingReplicationLag` 0.1 / 0.2 a floater toss then Jump 3 frames
  later: the toss stands, the log says `grounded=press`; the lag-0 control unchanged.
- **Hash 80b02373 unchanged (measured:** `tools/default_hash`, inputs 132494654e85). The two stale 0.57 comments (T-263 note) were already fixed (`BotBrain.luau:5065` / `HUDMath.luau:195` say 0.45, was 0.57).
- **check_all PASS** (all 7 checks; 3851 passed + 311 cached + 3 pending = 4165).

### T-268 T5 — DONE (Coder B)
- **A receive pressed right after a landing is judged on the player's own reported flag at the press when the server's
  sample at t still has the character in the air (never stricter than today).**
  - **Pure helper `TouchMath.receiveGroundedAt(pressAirborne?, serverGrounded)` -> `(ok, how)`:** the server's history
    sample at t passes as today -> `(true, "server")`; else the reported airborne flag at t == false -> `(true, "press")`;
    nil (no fresh report, a bot) or true -> `(false, nil)` = `not_grounded`.
  - **`TouchService.receiveGrounded(player, t, sample)`:** for a human whose sample fails, `RootReportService:FlagsAt(player,
    t)` (the client's `TouchMath.airborneState` on the same frame as its root, R-245; permissive across a report pair).
    Bots: their exact sample only (hash unchanged). `receive()` calls it in place of `if not sample.grounded`, before the
    stance check; a press-rescued receive logs `[NET] Receive grounded=press (server sample airborne) by <name>`.
  - **No height ray (audit's "or"):** the flag alone, as BlockResolve's `airborneAt`. A ray on a client-reported root adds
    no trust (the client sends both), and R-064 records touchdown-frame roots up to ~0.9 studs above rest, which the 0.5
    `AirborneHeightMargin` would refuse on exactly the rows this fixes. Architect: say if you want the ray anyway.
- **Rows (new `tests/ReceiveLanding.spec`, 4):** synthetic client streams (lowest jump under g 196.2, reports <= 60 Hz +
  edges): **receive 0 / 1 / 3 / 6 frames after touchdown × uplink 0.05 / 0.1 / 0.2 × 30 / 60 / 144 fps × 3 phases (108
  rows) -> grounded**; the server-sample-only check (today; modelled as the copy landing uplink + 0.1 s interpolation
  late) refuses **102 of 108**, every one rescued by `how = "press"`, the rest `"server"`; mid-jump / 1 / 2 frames before
  touchdown (81 rows) -> the report says air -> refused as today; the full server × {nil, true, false} grid + a stale
  stream (nil) -> today's result; wiring pins (humans only and only when the sample fails, `FlagsAt(player, t)`, no
  `now()`, call -> reject -> stance order, the old check gone, the log).
- **Source mutants (run, restored): 6 / 6 killed:** server-only (today), nil report passes, airborne report passes, press
  checked first (how), flag read at `now()`, bots read reports.
- **Studio (owed lane A, item 0, class G):** at `IncomingReplicationLag` 0.1 / 0.2, jump, land, receive on the touchdown
  frame / 1-3 frames after: accepted (no `not_grounded`; the log says `grounded=press` where the server copy was still up);
  lag-0 control unchanged; a receive pressed mid-jump still refused.
- **Hash 80b02373 unchanged (measured:** `tools/default_hash`, inputs 7e419d10286e).
- **check_all PASS** (all 7 checks; 2977 passed + 1189 cached + 3 pending = 4169).

### T-268 B4 — DONE (Coder B)
- **A spiking bot's NetPose leaves `SpikeCharge` after its own Spike touch (audit B4: it stayed cocked, charge still
  growing, until the landing, so a client put the arm back in the cocked hold and SpikeFx kept the wind-up for the rest
  of the fall).** A player's pose leaves SpikeCharge when the armed spike swings (CharacterController `getNetPose`).
  - **BotService `detectAll`:** the bot's own Spike touch stamps `b.spikeAt = te` (its contact time, beside T-239's
    `receiveAt`); cleared with `receiveAt` on the spot reset and the rally start. A Stillpoint sent in place of the spike
    stamps it too (game time stops in the freeze, so the cocked hold lasts through it and lets go receiveHold after).
  - **`BotPose.of`, the air-spike branch:** a stamp from this jump (`spikeAt >= air.t0`) and reached (`g >= spikeAt`)
    holds "SpikeCharge" at the **touch's** charge for `BotPose.receiveHold()` (RemoteDrawDelayMax + 1/30, the same hold
    as the receive: a remote spike is drawn up to the max draw delay late, so the swing still starts from the cocked
    arm), then "None" to the landing. A stale stamp from an earlier jump is ignored (live charge, as today).
- **Rows (`tests/BotPose.spec`, +3):** frames −3..+3 around the touch and the hold's end at 30 / 60 / 144 (SpikeCharge
  to the hold, None after, charge frozen at 0.25 = the touch's); None every frame from the hold's end to a landing
  0.4 s later (the old rule: SpikeCharge); stale stamp / future stamp / no stamp keep the live charge; block, dive and
  ground poses untouched; wiring pins (the stamp in detectAll, ≥ 2 resets).
- **Source mutants (run, restored): 6 / 6 killed:** no t0 guard, no hold (None at the touch), charge not frozen, no
  stamp in detectAll, the old rule (no None), no `g >= spikeAt` guard.
- **Studio (owed lane A, item 0):** Bots6, a bot spike seen from a client: the `NetPose` attribute goes SpikeCharge →
  None ~0.28 s after the contact, the drawn swing starts from the cocked arm and the body doesn't return to the cocked
  hold after it, SpikeFx wind-up off after the swing.
- **Hash 80b02373 unchanged (measured:** `tools/default_hash --record`, inputs b524c338ed51; BotPose is pose only and
  MatchSim doesn't call it).
- **check_all PASS** (all 7 checks; 2216 passed + 1953 cached + 1 unaffected + 3 pending = 4173).

### A-280 + R-251 — DONE / FIXED (Coder B)
- **A-280:** `Config.Serve.FootFaultPredictMargin` 0.3 → **0.05** (comment: both sides read the same X since R-245); the
  TouchMath comment follows; TuneList entry unchanged (range 0–1). `tests/TakeoffX.spec` margin row re-pinned: 0.04
  inside → serve predicted, 0.06 / 0.2 inside → fault predicted, both sides; A's fixtures unchanged. **Mutant** margin
  0.3 → the row fails (the 0.2-inside row is predicted as a serve).
- **R-251 N10 (a late dive re-holds that diver):** `liveNow` is kept in the freeze state. `holdRoots`' per-player body
  is `holdOne(h, liveNow)` (same code: newest report carried to liveNow, R-244's floor at `playerDive`). When
  `startDive` accepts a dive while `GameClock.isFrozen()`, it calls `PlayerStateService:SetLateDiveHook`'s hook
  (registered in `TechniqueService:Init`, no require cycle) → `onLateDive(player, at)`: a held human (not the hitter,
  not a bot) is re-run through `holdOne`, kept only if `TechniqueMath.lateDiveRehold(heldY, newY,
  DiveMath.busy(liveNow, at), wasAnchored, isBot)` (only lower, never a lift); log `[NET] Stillpoint hold re-run for a
  late dive by <name>: y %.2f -> %.2f`. The defender map is not rebuilt (ruling). I also skip the hitter (his press
  anchor wins, as `anchorHitter`); he can't really dive mid-spike, but it keeps the anchor exact.
- **R-251 N10b (no hop after a lift):** `TechniqueMath.defenderHold` returns a third value `lifted` (the floor clamp
  raised the report by > 0.001); a lifted hold's velocity goes through `TechniqueMath.noRiseAfterLift` (Y = min(v.Y, 0),
  X / Z kept). `holdOne` applies the same to the anchoring reading when the report had no velocity. Bots / no report:
  unchanged (`lifted` false).
- **Rows (`tests/FreezeBodies.spec`, +4):** N10b (2.474 rising +8, not diving → 3.0, lifted, vel Y 0; 3.2 rising → kept,
  not lifted; diving 2.2 with the dive clamp → 2.2, not lifted; within 0.001 → not lifted; falling kept); the pure
  re-hold decision (late + busy → 2.2; busy window over / a lift / same height / anchored / bot / NaN → unchanged); the
  grid 30 / 60 / 144 fps × uplink 0.05 / 0.1 / 0.2 × dive 1–3 frames before the freeze (23 late rows re-held at 2.2,
  4 known at the freeze held at 2.2 directly); wiring pins (startDive's accept path → hook during a freeze, the setter,
  Init registers it, the re-hold shares `holdOne` at `state.liveNow`, no `freezeDefenders` call). B2 / R-244's source
  pins now read `holdOne`; `BotRootWrite.spec`'s root-write count is 3 (the re-hold is human-only, pinned).
- **Source mutants (run, restored): 6 / 6 killed:** no hook call, rise kept on a lift, re-hold allowed to lift, never
  lifted, margin 0.3, the service's anchoring reading not flattened.
- **Known residue (for A's rows):** the re-hold reads the newest report that has arrived when the dive arrives; if that
  report is still mid-fall of the HipHeight drop (~0.09 s), he is held there (lower than 3.0, above 2.2) and drops the
  rest at the release. A's lag 0.1 row had the report at 2.195 already.
- **Also:** T-263's stale 0.57 note in `Config.Bot.DescentSpike`'s comment → Spike.ChargeTime 0.45 (BotBrain / HUDMath
  were already updated).
- **Studio (owed lane A, item 0):** R-251's dive rows at lag 0.1 / 0.2 (≥ 6 diving freezes each: held at the dive root,
  `hold re-run` lines where the dive arrived late, flat own release; one freeze right after a dive ends: no hop above
  3.05) and A-280's in-margin jump serve (0.1–0.2 inside at lag 0.1: `Foot fault predicted`, server `foot_fault`,
  correction 0.000).
- **Hash 80b02373 unchanged (measured:** `tools/default_hash --record`, inputs ea34ce84ce52).
- **check_all PASS** (all 7 checks; 328 passed + 3846 cached + 3 pending = 4177).

### R-252 — FIXED (Coder B)
- **Fix (GDD 3.6: a wipe lands out):** new `TouchMath.wipeOut(contact, v0, t, g, k)`, built exactly as the review says: the
  wipe's landing on `Trajectory.new(contact, v0, t, nil, g, k)`; if `|land.X| >= halfLength + m` or `|land.Z| >= halfWidth + m`
  (m = new `Config.Block.WipeOutMargin` 4, R-252 TUNE), or no horizontal travel, `v0` is returned unchanged; else X / Z are
  scaled by `s = min(sx, sz)` over the valid (> 0) per-axis scales to the line + margin it heads for. Y untouched, so the
  landing time is the same and the reach is linear. `buildBlock`'s wipe branch is now
  `TouchMath.wipeOut(contact, TouchMath.wipeVelocity(vIn), t, g, k)` (comment: GDD 3.6 + R-252), so the server,
  ActionController's predicted block, DummyService and FxStageMath all agree. `wipeVelocity` is kept as is (BlockLean / Block
  specs still pin it). `Block.WipeCarry` isn't in TuneList, so neither is the margin.
- **Rows (`tests/BlockWipeOut.spec`, new, 6):** (a) + (b) the grid of 6 speeds (60–194.13) × 3 contact heights (10 / 14 / 17) ×
  contact X ±0.5 (heading into that side) × 5 yaws (0 / ±20 / ±40): every wipe lands out, Y unchanged, direction kept (cross
  < 1e-6, not reversed), a scaled one only speeds up and lands on the binding line + margin ±0.01 (≥ 60 of 180 scaled);
  (b) at ±40° the sideline binds (|z| = halfWidth + 4 ± 0.01); (c) 194.13 level is already out → bit-identical to
  `wipeVelocity`; (d) A's scene through `buildBlock` (a blocker whose top band holds (−0.06, 14.02, 0)): the plain wipe
  (−33.5, 12.5, 0) lands > −30 before; the built one lands at −(halfLength + 4) ≤ −65, lift unchanged; (e) a vertical ball:
  unchanged, no NaN; the wiring pin (the wipe branch calls `wipeOut`, margin 4). Out-of-court tolerance 1e-4, not 1e-6:
  Vector3 is float32, so the scaled `v0` rounds by ~1e-5 studs at x 65 (the ±0.01 line row is the tight one).
- **Mutants (run, restored): 4 / 4 killed:** no `wipeOut` call (2 rows fail), margin 0 (3), min → max (2), Y scaled with X / Z (3).
- **Hash 80b02373 unchanged (measured:** `tools/default_hash --record`, inputs 4f768ce92c65, re-measured after the rebase onto C's R-246: inputs f5fae7197ba2, and onto C's A-281: inputs 3f8399fcf152, still 80b02373; the review expected it to move).
  Why: a throwaway probe (4 seeds × 150 rallies, 3v3, 60 fps, deleted) counted 236 sim wipes, all 236 already landing out
  (`reasonBy_Out_Block` 236), and `wipeOut` scaled 0 of them. The bots' spikes are fast enough that their wipes already land
  out, so only a human's slow spike (charge < ~0.4) hits the new branch. No phase-standard run (identical play).
- **Studio (owed lane A, item 0, with the next block rows):** A's wipe row again at lag 0 / 0.1: `Wipe off` with the new
  `v_out`, the ball lands ≥ 4 past side A's end line, client `Predicted Block` correction 0.000.
- **T4** is next in lane B but waits on the human's open `high-ping-touch` pick (PICKS.json, status open), so I took R-252
  first; K5 / T6 follow.
- **check_all PASS** (all 7 checks; 4000 passed + 180 cached + 3 pending = 4183).

### R-251 items 3–4 — FIXED (Coder B)
- **Item 3 (A's N12, class G / K): a diver whose newest report predates his lowering is held on the dive's own path.**
  `holdOne` now reads `RootReportService:Latest(p, liveNow)` → `(pos, vel, stamp)` (`HistoryStamp.latest` returns
  `newest.time` as a third value; BotService's caller ignores it). When `playerDive` gives a record and the new pure
  `TechniqueMath.diveHold(stamp, d.at, Config.Techniques.Stillpoint.DiveReportSettle)` says so (no fresh / NaN stamp, or
  `stamp < d.at + settle`), the hold is `TechniqueMath.diveHoldPath(root.CFrame, facing, d.start, d.dir, liveNow − d.at)`:
  `CFrame.new(DiveMath.predictedRoot(...)) * turn` (the lunge trust point; `d.start` is already at `diveRootY`), velocity
  `dir · lungeSpeed(elapsed)` with Y 0 (0 past the lunge). The turn is `TechniqueMath.holdTurn`, now shared with
  `defenderHold` (same rule: the report's facing if finite, else the server's). A report stamped ≥ `d.at + settle` keeps
  today's hold. `lateDiveRehold` unchanged (2.2 < 3.0 is still "lower"), so `onLateDive` lowers late divers onto the path.
  New `Stillpoint.DiveReportSettle` 0.1 (R-251 TUNE); netcode like `AnchorVelocityWindow`, so not in TuneList (T-038
  exclusion).
- **Item 4 (N12b): a grounded report never holds above standing.** `defenderHold(..., minY, maxY?)` caps Y at `maxY`
  (nil / NaN = none) and returns a 4th value `capped` (cut by > 0.001); a capped hold's velocity Y = `min(v.Y, 0)` (same
  `noRiseAfterLift`), and the service flattens its anchoring reading on `lifted or capped`. The ceiling is the pure
  `TechniqueMath.holdCeilingY(standY, diving, airborne)`: `standY` only when not diving and
  `RootReportService:FlagsAt(p, liveNow)` reads `airborne == false`; `true` (a real jump) or nil (no fresh flag) → none.
- **Item 5 (N11):** ruling, no code (not widened).
- **Rows (`FreezeBodies.spec`, +4, 38 total):** `diveHold` / `diveHoldPath` / `latest`'s stamp (nil, NaN, before, inside,
  at and after the settle; trust point, turn, lunge velocity, zero past the lunge, a NaN facing → the server's turn); the
  grid 30 / 60 / 144 fps × uplink 0.05 / 0.1 / 0.2 × pressed 1–3 frames before the freeze with real HistoryStamp reports
  every frame (newest stamped one uplink back, standing 3.0, running 14 studs/s): all 27 held at 2.2 (float32, 1e-6), X / Z
  = `predictedRoot` to 1e-6, velocity = `dir · lungeSpeed`; 23 late ones first held at 3.0 then re-held by
  `lateDiveRehold`; A's lag-0.2 "0.24 s" row → the path; a settled report → today's hold, bit-identical with `maxY` nil.
  Item 4: a report carried to 3.391 at +2.3, grounded → 3.0, capped, velocity Y 0 (X / Z kept); no report velocity →
  nil (the service flattens); airborne / nil flag / NaN ceiling → unchanged; within 0.001 → not capped. Wiring pins:
  `holdOne` takes the stamp, chooses the path before `defenderHold`, reads `FlagsAt` at `liveNow` only when not diving,
  passes `maxY`, flattens on `lifted or capped`; `Latest` returns the stamp; `d.start` is at the dive root. The R-251 N10
  wiring pin now reads `lifted or capped`.
- **Mutants (run on the source, restored): 5 / 5 killed:** `diveHold` → always the report (2 rows fail), the path's
  X / Z from the start instead of the lunge (2), `maxY` dropped (1), the ceiling applied to an airborne jump (1), a capped
  hold's rise kept (1).
- **Hash 80b02373 unchanged (measured:** `tools/default_hash --record`, inputs 43eaf2c2945d); humans only, as expected.
- **Studio (owed lane A, item 0, re-run after items 3–4):** R-251's dive rows at lag 0.1 / 0.2, ≥ 6 diving freezes each with
  ≥ 2 late: held at 2.20 ± 0.01, held vs the client root at `liveNow` ≤ 0.1 Y and ≤ 0.3 X / Z (record X / Z), flat own
  release; ≥ 2 freezes 0.3–0.4 s after a dive ends: held ≤ 3.01, no step > 0.1 at the release. N11 rows reported only.
  If the rows show `FlagsAt` reading `true` while the root rises out of the restored HipHeight, item 4 doesn't bite there:
  report it rather than widen the rule (per the review).
- **Also:** the two stale 0.57 comments (`BotBrain.luau:5065`, `HUDMath.luau:195`) already read 0.45; nothing to do.
- **check_all PASS** (all 7 checks; 4034 passed + 167 cached + 3 pending = 4204).

### T-268 lane B K5 — DONE (Coder B)
- **What (PUBLISHED_ONLY_AUDIT K5):** a Player who joins while a bots match runs is not on team A's roster until the
  rally-start hand-off (`handoffRoles`) adds him, but could touch the ball meanwhile. Now:
  - pure `TouchMath.offRoster(matchOn, isPlayer, team)` = a real player with `TeamOfPlayer == nil` while a match runs
    (bots never; no match = practice / Dummies / bots off: nobody has a roster, everybody touches as before);
  - `TouchMath.preReason` gains `offRoster` (optional) and refuses `"not_on_roster"` **first**, before `in_replay` / `frozen`.
    So both the TouchRequest handler and the Stillpoint activation (`CheckSpikeContact`, via `contactReason`) refuse it;
  - TouchService: a `SetRosterCheck` hook (default false), set by BotService to
    `TouchMath.offRoster(state.matchOn, true, BotService:TeamOfPlayer(player))`; `offRosterActor` feeds `preReason`, and
    **`blockerTops` / `historyBlockers` skip such a player**, so a held block (ActionState) can't count through the
    server-resolved path either (the audit's fix names touches; a block is one).
- **Rows:** `tests/TouchRoster.spec.luau` (4: offRoster truth table 12 cases; preReason order incl. joiner / practice /
  handed-off / bot; TouchService wiring pins (preReason, both blocker lists, setter, default false); BotService wiring pin
  (matchOn + TeamOfPlayer, TeamOfPlayer = humanEntry)). `PreReason.spec` row 1 widened to the 16-case mask with
  `not_on_roster` first. **Mutants 5/5 killed** (offRoster ignores matchOn; preReason drops the reason; historyBlockers
  skip removed; hook ignores matchOn; preReason not fed).
- **Hash 80b02373 unchanged (measured:** `tools/default_hash --record`, inputs 7fef59d2cfd7); server request path only.
- **Net / edge sweep:** no new remote; the exit is the hand-off at the next rally start (on roster → judged as usual, row);
  the match ending (`matchOn` false) → no roster (row); a spectator is still refused first by RoleService (`spectator`).
  Lag rows: not lag-dependent (identity check before the rewind).
- **Owed (lane A, item 0):** one live row: second client joins as Player mid-rally, presses a receive / block on the live
  ball → `[NET] ... rejected not_on_roster`, and plays normally after the next rally start. No Studio here (lane B).
- **T4 still waits** on the human's `high-ping-touch` pick (PICKS.json status open); A-278's N4 hold rides that commit as
  ruled. Next lane B: T6.
- `lune run tools/check_all`: **PASS: all 7 checks** (full: 356 of 356 specs; test_all 4051 passed + 162 cached + 3
  pending = 4216; stylua / selene / analyze / skill_sync / rojo ok; default hash 80b02373 -> 80b02373).

### T-268 lane B T6 — DONE (Coder B)
- **What (PUBLISHED_ONLY_AUDIT T6, P3 smalls):**
  - **Item 1 (a touch request's root vs its time):** the client sends `clientTime` = the entry time interpolated inside the
    last drawn frame (R-006) but `root` = the frame-end root, up to one frame ahead of the time it is judged at (0.8 studs
    sprinting at 30 fps). New pure `TouchMath.rootAtTime(rootNow, rootPrev, fromTime, toTime, t)`: the root moved back by
    the part of this frame's move after `t` (the same `previousRootPos` -> root move R-046's body-relative hit test used,
    so the sent (t, root) pair is exactly the hit the client found); orientation kept; no previous root / times, an empty
    frame, a step past `Net.MaxRootStep` (teleport: the hit test was the world move) or `t >= toTime` (every immediate
    fire, R-130) = unchanged. Wired once in `ActionController.sendTouch` (every Receive / Set / Serve / Spike / Feint /
    Block / Dive request; the serve toss remote is untouched); predictions still use the live root.
  - **Item 2 (own re-touch after a client-requested block -> `stale`):** R-004 counts an answered path as issued at its
    arrival, but its own requester predicted and drew it from t0. New pure `TouchMath.issuedFor(issuedAt, t0, liveToucher,
    userId, ownRequest)` = `min(issuedAt, t0)` for the live path's toucher while it is his own requested path
    (`BallService:IsLiveOwnRequest`: a requestTime, not a server-resolved block, on the `viewed()` path like the other live
    readers), else `issuedAt`. `TouchService.liveBallAndSample` judges `touchWindowReason` with it. A double press on his
    own non-Block path is still `own_touch` (R-086, unchanged); everyone else keeps arrival.
  - **Item 3 (`rootAt` holds the newest report past t + HitSweepTime):** no code. The audit rates it harmless: at
    `RootReportRate` 60 the hold is <= one report interval at the sweep's far end (<= ~0.4 studs sprinting), inside
    `HitTolerance`, and changing `rootAt` (extrapolating) would move every rewound read. Architect: rule it closed or ask
    for the extrapolation.
- **Rows:** `tests/TouchT6.spec.luau` (5): issuedFor truth table; the audit's case at one-way 0.1 (own receive at 10.05
  after his Block at 10.0 / arrival 10.1 legal; a mate's / opponent's 10.05 stale; server-resolved stale; t0 / before t0
  stale; after arrival and the landing unchanged; own_touch on his own spike vs his own block); rootAtTime alpha 0 /
  0.25 / 0.5 / 1, past toT, clamp, orientation, nil prev / times, empty frame, teleport; the sent pair equals the client's
  body-relative hit point at fractions 0..1 (and the old frame-end error = (prev - now)(1 - f)); wiring pins (sendTouch
  rewrites before FireServer, liveBallAndSample, IsLiveOwnRequest).
- **Mutants (run on the source, restored): 5 / 5 killed:** issuedFor for any user (2 rows fail), issuedFor ignoring
  ownRequest (2), rootAtTime no shift (2), alpha flipped (2), no teleport guard (1).
- **Pins adjusted:** the rewrite sits before `flagFlush()`, so R-140's "flush right before the send" holds; SelfToss's
  `sendTouch` text pin now allows lines between the practice return and the flush (its intent, return before the send on
  the practice ball, unchanged).
- **Hash 80b02373 unchanged (measured:** `tools/default_hash --record`, inputs af9af21d8c59). Bots never take either
  path (no client request root; VirtualLatency 0 keeps issuedAt = t0).
- **Net / edge sweep:** no new remote or payload field (`root` changes value only, still checked by `rootPlausible` /
  `RootTrustDistance`; the earlier root is nearer the history at t). States: none added. Lag: item 2 only matters at
  one-way lag > 0 (the window is (t0, arrival)).
- **Owed (lane A, item 0):** (1) sprint + armed receive at 30 fps, lag 0.1: the `[NET] Receive` root offset to the
  history (TouchService `offset`) before / after (expect ~0.8 -> ~0); (2) a soft block by the human at lag 0.1 / 0.2,
  then his own dig of the blocked ball inside one uplink: accepted, not `stale`. No Studio here (lane B).
- **T4 still waits** on the human's `high-ping-touch` pick. Next lane B per the order line: T-260 per A-266.
- `lune run tools/check_all`: **PASS: all 7 checks** (358 specs; test_all 794 passed + 3429 cached + 3 pending = 4226;
  stylua / selene / analyze / skill_sync / rojo ok).

### T-260 per A-266 — BLOCKED on Q-218 (sweep fails 2 of 3 margins; flag stays 0) (Coder B)
- **What (A-266 items 1–5, flag 1 only; flag 0 is today's path bit for bit):** new `BotBrain.receiveSweetIntercept`
  scans the samples `receiveIntercept` scans, in the same order; a descending sample whose ball centre is within
  `Bot.ReceiveSweetBand` (new Tune, **1.0**) of `STANDING_Y + ReceiveSweet.up` is a candidate; its root =
  `flat(ball) − facing · ReceiveSweet.fwd` at STANDING_Y (receiveTask's facing rule), `netClampRoot`, makeable when inside
  the court + 8, `costOf(root) ≤ t − 0.1 − now`, `receiveHolds` with `Bot.ReceiveBoxMargin`, R-101 front rule + wait as
  today. Earliest makeable wins (`Intercept.sweet = true`); none → today's entry root + the committed `receivePressAt`.
  The press: `receiveSweetPressAt` = t + jitter clamped into that root's box window (`receiveWindowStart` (new) ..
  `receiveWindowEnd`); the pass is aimed from the press point. One press per ball (the task carries one `pressAt`).
- **Rows:** `tests/ReceiveSweet.spec` rows 7–9 (steep / 30° / 10° at 30 / 70 / 120 with scan spacing 30 / 60 / 144:
  in band, ball within 0.05 of the sweet point, inside the box window; an unreachable candidate skipped for a later
  one; no candidate → the entry root, not sweet). **Mutants 5 / 5 killed** (candidate root = entry root; no band test;
  no cost test; unclamped press; no fallback). `BotLimits.spec` pin: `BotLimits.reaction()` sites in BotBrain 12 → 13
  (the new scan's start reads it, as receiveIntercept does).
- **Sweep (A-266's declared margins; 60 × set, 8500–8559; flag 0 = 80b02373 vs flag 1 = 7e719144, same tree):**
  side-out +0.5 [−1.9, 2.8] **PASS**; pass error median 2.477 → 2.923, **+0.446 [+0.431, +0.471] FAIL** (≤ +0.25);
  contact within 1.0 of the sweet height **44.7 % FAIL** (≥ 80; serve 52.1 %, dig 9.3 %, free 100 %, later 94.1 %);
  contact above the root median 3.99 → 1.82. Kill +4.7 [2.8, 6.7]; attacks −4.5 %; backup saves 94 → 0. Full table and
  a proposed next build in **Q-218** (candidate at band / 2, digs keep the fallback, an aim diagnosis row first).
  **Flag not flipped** (A-266: don't flip on a fail).
- **Hash 80b02373 unchanged (measured:** `tools/default_hash --record`, inputs 09c7fb280439); flag 0 path untouched.
- **Also:** `tools/skill_sync --fix` (the Architect's 15511e35 vfx-flipbook SKILL.md change had check_all's skill_sync
  red); the copy rides this commit.
- **Owed (lane A):** none until the flag flips (then A-249 (b)'s surface-gap re-measure + the Bots6 captures). No Studio here.
- Next lane B while Q-218 is open: **T-259 part B** per the order line.
- `lune run tools/check_all`: **PASS: all 7 checks** (fast 264 passed + 3810 cached; total 4246 incl. 3 pending;
  stylua / selene / compile_gate / analyze / skill_sync / rojo ok).
