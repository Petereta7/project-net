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

### R-153 — FIXED (Coder B)
A bot now dives at the same root height as a diving player: 2.2 on the T062 rig instead of the standing 3.0.
- **Code:**
  - `BotBrain.RIG_HIP = 2`. `BotBrain.diveY()` = `DiveMath.diveRootY(STANDING_Y, RIG_HIP)` = 2.2, using A's R-152 helper. On the rebase I took A's copy of the helper (same body; A's comment). I dropped my duplicate helper row, since StillpointDive already has it.
  - `BotDriver.lungeRoot` puts the root at `diveY()` for the whole dive (lunge + recovery). The next ground step stands the bot back at 3.
  - The bot's `dive.start` is at `diveY()`. `BotService:GetFreezeDefenders` and MatchSim `mapDefenders` (A's slice 2) both send `dive.start`, so the map gets the lowered root with no change there.
  - Planner: `BotBrain.windowDive`'s height band now uses `diveY() - Dive.BoxDown`. The band top drops from 3.0 to 2.2 (box + ball radius − margin).
    - `diveStart` / `retimeDive` aim at the descent through 1.6. That is still inside the lowered box (top 1.7), so they don't change.
    - `BotTeam.diveY()` (box height + 0.5 = 2.5, the attacker's estimate of what defenders can dive for) is left alone. It already matches the lowered reach (2.45) to within 0.05. Changing it would move the attack read for no real gain.
  - Side effect: a remote client lifts a diving bot's pose by its standing HipHeight × 0.4 (`BodyAnimator.diveLift`). With the root at 3, a bot's dive pose was drawn 0.8 studs too high. It now sits where a human's does. **Owed (lane A):** a Studio look at a bot dive (body on the floor, not floating or sunk).
- **Rows:**
  - BotDriver: at the dive start and mid-lunge (any fps / phase), `dive.start` is (goal X, 2.2, goal Z) and root Y is 2.2. After the recovery the bot stands at Y 3 again.
  - `tests/DiveRootParity` (new):
    - `diveY` is 2.2.
    - A ball whose centre stays at y 2.32 … 2.9 over the lunge is **not** planned as a window dive. The same path at 1.32 … 1.9 still is.
    - Mutation: with `diveY` stubbed to the standing 3, the high ball is planned again.
  - BotDriver mutation: with the standing root in `lungeRoot` / `dive.start`, the BotDriver row fails ("from the goal: got 0.8").
  - Two recorded-match rows changed because the rallies changed:
    - **MatchLog R-070:** seed 8507's 7-rally match now ends before frame 2499, so that case is gone. I found it again the same way: sticky call off, seeds 8500–8539. Seeds 8523, 8524 and 8539 qualify. The row now uses **seed 8523**:
      - bot 4's spike lands at frame 2014;
      - with the sticky call off, the ball is `not_assigned:dropped` at frame 2034;
      - with it on, bot 104's pre-dive is kept at frame 2016 and nothing is dropped.
    - **FirstBallAudit 6v6 recording:** seed 8402 now has 1 of 26 set plans with an empty option list. It is out of system (B, frame 6054): every non-setter was busy or airborne, so no hitter was free. The planner already handles this (no option chosen); this seed just never reached it before.
      - The row now accepts an empty list only when no option is chosen, and only for at most 10 % of plans.
      - This is a format check. The planner is unchanged.
- **Sweep:** `sim_sweep --matches 60 --seed0 8500 --length set --phases 4`, local.
  - Against the current default at 6022e83. Re-run from a temporary worktree, it gives **28586d40** / fed85348 / c581518a / 726f79cd, matching the Architect's hash.
  - **New default hash: 02c4fe16** / 3eb18d74 / fb8efc35 / df33486e.
  - 0 invariant failures, 0 rejected touches, no missing seeds, no failed workers, in both runs.
  - Paired diff (MEAN, 95 % CI by seed):

    | metric | change | 95 % CI |
    |---|---|---|
    | side-out | +0.7 | [−0.6, 1.9] |
    | first-ball side-out | +1.5 | [0.1, 2.9] |
    | dig | **−0.9** | [−1.7, −0.1] |
    | kill | +1.0 | [0.2, 1.7] |
    | pass quality | ±0 | |

    The dig drop is the expected result: the bots lose the reach a player doesn't have. Pre-dives in phase 0 went 893 → 990 (dug 65 → 62).
  - An earlier run before the rebase (against 325026de) gave the same picture: dig −0.8, kill +0.9.
- **Checks:**
  - `lune run tools/check_all` → PASS all 5, both before and after the rebase onto A's R-152 + T-092 slice 2 and C's cache.
    - Before: 261 s, 875 of 875.
    - After: 414 s, 687 passed + 1342 cached = 2029, fingerprint 9aa43a2fd9e5.
  - rojo build ✓.
- **Studio:** owed (lane A), the bot dive look above.
- **Next:** T-096 part 3 per A-108 (pin slide → capped "Max" fall-back → setter-call rule).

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

### R-157 — FIXED (bot dive ends standing; atRest refuses a non-standing root; hash 02c4fe16 unchanged) (Coder B)
- **Fix (`src/shared/BotDriver.luau`):**
  - `stepBody`'s dive branch: when `DiveMath.busy` turns false, `b.dive = nil` **and** `b.pos` gets Y = STAND on the same frame (a
    player's HipHeight is restored at that instant). Before: the stand-up waited for the next full ground step, which a rally-over
    (`task = nil`) or passive body never takes → it stayed at the lowered 2.2 root through the dead-ball pause.
  - `atRest` returns false when `|pos.Y - STAND| > 1e-6`, so any future path that leaves a non-standing root gets the full step
    (which stands it up). The rally-over loop is untouched (a dive in progress still plays out).
- **Rows (`tests/BotDriver.spec`, 2 new):**
  1. A dive whose task is cleared mid-lunge (rally over), and the same with `passive = true`, at every GRIDS fps / phase (30, 60, 144):
     Y == 3 on the frame the dive ends, then `atRest` and Y == 3 on every frame for 2 s.
  2. Equivalence table (standing no task / on its base goal / just-ended dive with no task, passive, on its base goal / landed air):
     `atRest` as expected (false for the 2.2 roots), and one `stepBody` gives the full ground step's result (same XZ, Y 3, zero vel),
     at rest afterwards.
  - Mutations: without the stand-up line, row 1 fails; without the atRest guard, row 2 fails.
- **Sweep:** `sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --against .cache/sweeps/r153/on2` (local, 11 m 48 s):
  **02c4fe16 / 3eb18d74 / fb8efc35 / df33486e**, identical to the default. 0 invariant failures, 0 rejected touches, no missing
  seeds, no failed workers. MatchSim resets positions between rallies, so the hash doesn't move.
- **Checks:** `lune run tools/check_all` → PASS all 5 (235 s; affected 54 of 186 specs; 593 passed + 1470 cached = 2063;
  fingerprint 4151180a1731). rojo build ✓.
- **Studio:** owed (lane A, with R-153's look): a bot that dives on the last ball stands at floor height through the dead-ball pause.
- **Next:** the Medium-tempo hit trace from the kill table (lane B), unless the Architect orders otherwise.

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

### T-137 — DONE (Coder B)
- **What:** the bot setter plans a **jump set** next to its standing set and takes it when it scores better; behind `Bot.JumpSet`
  (TuneList, Config default **0**: it did not win the phase standard, below).
  - `BotBrain.jumpSetCandidates` (pure): for each charge 0 / 0.5 / 1 (the player's standing `launchVy`, no special powers) the falling
    pass's time at the jumping set box's centre (`descendingAt`: our side, after the reaction), spot under the ball (net wall body
    clear), take-off `jumpAt = t - 0.03 - apexTime` so the **apex is the set press** (the ball is in the box then → the Set fires at
    the apex), charge start `jumpAt - charge × Jump.ChargeTime`; kept only if the setter gets there by then (`reachW`, its reaction
    in), moves ≤ `Bot.JumpSetMaxMove` (8) and keeps `Bot.JumpSetReserve` (30) stamina after jump + charge + set. A pass too low has none.
  - `BotBrain.jumpSetPick` (pure, rule 1): stand unless the pass is within `Bot.JumpSetMaxPassOff` (6) of the setter target; a jump
    wins when it contacts earlier **and** higher, keeps the set choice's value (`BotTeam.setValue` of chooseSet's pick; a call ranks
    100 + its tempo's rank, so a slower fall-back never beats the called tempo) and drifts ≤ `Bot.JumpSetDriftSlack` (2) further off
    the setter target; highest passing jump first.
  - `assign` touch 2: one `plannedSet(t, p, jump?)` (call, else chooseSet) for the stand and every jump (setContact rides the jump's
    root: `BotBrain.setContact(..., jump)`); the audit records only the set taken (`setplan.jump` = the charge). Never for a human
    setter or out of system. `BotBrain.jumpSetTask`: goal = the spot before the charge, `jumpAt` / `jumpCharge`, standing,
    `jumpSet = true`; the backup / hitter timing use the jump's contact. Draws no extra rng.
  - `BotDriver`: a jump set's take-off is braked like a standing attack's (no carry); the same path for MatchSim and BotService.
    MatchSim `setcontact` gains `jumpSet` (nil when standing).
  - Measured first (seed 8500): on a pass **on target** the jump contact is 5–7 studs upstream of the setter target (standing ~1),
    so the drift rule keeps standing sets; jump sets come from tight / high passes, where the jump contact is the closer one. That is
    the spec's "tight high pass → jump".
- **Rows** (`tests/JumpSet.spec.luau`, 7): pick table (16 rows: tight high → jump; no candidate; highest passing; pass off at / just
  inside the max; drift over / at the slack; lower value; no set from the jump; nothing standing either; slower / kept called tempo;
  later; lower); candidates on built passes both sides (3 charges, ball at the box centre, falling, apex = press, spot under the ball,
  cost; low pass / far / tired by 0.01 / tap only at the reserve / going over the net = our side only / gone over / no time);
  assign on captured 6v6 worlds (seed 8402, 12 rallies) at SetByTempo 0 and 1: **JumpSet 0 = the captured plan field by field**;
  JumpSet 1 with the pass 3.5 studs tighter: 13 / 19 and 11 / 18 jump set (good passes: 1 and 3), every jump task consistent
  (charge, standing, press at the apex, spot, on it before the charge), tempo sets from the jump pass the hitter's point
  **worst 0.0000 studs** (11 checked; ≤ 0.5), and tired / far / human / low pass stand; driver: contact at the apex **± one frame at
  30 / 60 / 144 fps** (both sides, all 3 charges), root at the apex height, ball in the set box at the apex, take-off at the plan with
  the planned charge; a setter still sprinting at take-off jumps standing (no carry); MatchSim seed 8500 30 rallies flag 1: 4 jump
  sets of 64, highest contact jump 15.40 vs stand 6.04, no invariant failure.
  - **Mutations (each fails its rows):** no drift rule, no stamina reserve, apex at t (not the press), setContact ignoring the jump,
    a human setter jumping, no move cap, no pass-off rule, no driver brake for sets.
- **Measure:**
  - flag 0: `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/s2/off0` → **IDENTICAL**, 32 sets (Config hash only);
    the 60 × 4 default arm's phase 0 = **04d098c6** (the default hash). After that only stylua, one type annotation and the
    `setplan.jump` field (nil when standing) changed.
  - flag 1 vs default, 60 seeds × set × 4 phases, paired (`--against`): side-out 59.7 → 60.2 (+0.4, CI −0.5..1.4), first-ball
    side-out 48.0 → 48.7 (+0.7, CI −0.3..1.8), dig 37.3 → 36.8 (−0.5, CI −1.3..0.2), kill 46.9 → 47.5 (+0.6, CI −0.2..1.4), pass
    quality 0.839 → 0.826 (−0.013 *; that metric is the **set contact's** distance from the setter target, so it reads the upstream
    jump contact, not worse passes); **0 invariant failures**, 0 rejected touches. Jump-set share ~5–7 % of sets (seed 8500: 7 / 100
    in a set, 4 / 64 in 30 rallies), contacts 12.6–15.4 studs vs ~6.0 standing.
  - **No win (no CI excludes 0 on side-out / kill), so `Bot.JumpSet` stays 0** per spec 2. Bots pass on target, so jump sets are
    rare in bot play; the value is on tight passes (a player's). Flipping it is the Architect's / human's call.
- **Checks:** `lune run tools/check_all` → PASS all 5 (233 s; full 199 of 199 specs; 2080 passed + 101 cached = 2181; fingerprint
  13bc04832b22). rojo build ✓.
- **Studio:** owed (lane A): a bot jump set (flag 1, tight pass) looks like a player's jump set (jump, Set in the air at the apex).
- **Next:** check bots use T-132's spots when it lands; T-096 part 3 step 3 (A-108 (b) pin slide) per the 10:15 PM order line.

### Bot.JumpSet default 1 + MatchSim serve-memory fold — DONE (Coder B)
- **Checks:** `lune run tools/check_all` → PASS all 5 (193 s; full 204 of 204 specs; 2128 passed + 101 cached = 2229; fingerprint
  fa9abd8daf91), on the tree rebased onto 88ca999 (C's T-132 slice 2 / A's R-164). rojo build ✓. CI: on push.
- **What changed:**
  - `Config.Bot.JumpSet` 0 → **1** (Architect 11:22 PM Nov 30 decision; comment says why).
  - `MatchSim.swapSides` folds C's T-131 2b note: `BotServe.flush(serveMem, serveTrack)` then `SideSwap.memory(serveMem)`, as
    BotService does, so the side-keyed pass books move with the teams (only read with `Bot.ServeIntent 1`; default 0, so no hash
    effect). MatchFormat.spec swap row: books swap sides, keep their receivers, an open serve is booked before the swap, track cleared.
  - JumpSet.spec: the captured worlds and the "JumpSet 0 = the captured plan" check pin `Bot.JumpSet 0` (the standing baseline).
  - SetCall.spec: at the new default the captured worlds (one match, seed 8402) differ; in 33 of 177 flag-0 calls the human caller,
    moved next to the ball, is itself the set owner (role setter or cheapest out-of-system bidder). The row now counts those and
    asserts one set owner (the caller, not the bot) and that it owns it only as the role setter or out of system; every other call
    is checked as before (flag 0: 154 as called / 23 fall-backs, flag 1: 186 / 24, worst miss 0.0001).
- **New default hash: 113b5f36** / 4d8de867 / 0d3d6008 / 68cdc350 (60 seeds from 8500 × set × 4 phases, `--metrics-only`,
  `.cache/sweeps/s2/jsdef`, registered in the sim cache). Phase means side-out 60.2, first-ball 48.7, dig 36.8, kill 47.5, pass
  quality 0.826 = T-137's flag-1 arm exactly, so nothing else merged since moved the sim. Open comparisons re-base on 113b5f36 (old
  default 04d098c6).
- **Studio:** owed (lane A): bot jump set row, already listed under T-137.
- **Notes for Architect:** none.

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

### R-165 — steps 1–2 DONE, cause not found offline; step 3 waits on the Studio numbers (Coder B)
- **Step 1, the tally (`src/shared/JumpSetTally.luau`, pure, recording only):** per team, one entry per pass (a replan of the
  same ball overwrites it, a new ball closes it): **planned** (bot setter's set plans), **in** (in system with `Bot.JumpSet` on:
  the plans that look for a jump), **cand** (≥ 1 jump candidate), **picked**, **exec** (bot set contact in the air on a jump set
  task), and **air x/y** (airborne set contacts / all bot set contacts, whatever the task: the check for cause (c)). It also
  counts **why** jumps were turned down: `jumpSetCandidates` / `jumpSetPick` take an optional `why` table and count each charge /
  jump under its first failing rule (time, net, stamina, move, reach; passOff, value, later, lower, drift, higher). The pick logic
  is the same `and` chain written as `elseif`s (the same pick, a row checks it with and without `why`).
  - The game prints it at the end of the existing rally line: `[NET] Bots rally over: ... (A-B); jump sets A planned .. in .. cand
    .. picked .. exec .. air ../.. (no: ...) | B ...` (since the bots spawned). The plan counts come from `World.jumpSetTally` (BotService
    `world()`); the contacts from `onChanged` on a bot's Set (its task's `jumpSet`, `b.air`).
  - MatchSim keeps `sim.jumpSetTally` (not in `stats`, so no report / hash moves); `lune run tools/match_one <seed> 6 <rallies>`
    prints the same line. DecisionParity drops the field from its world capture (not a planner input).
  - **Sim numbers (default config, seed 8500, 40 rallies):** `A planned 26 in 22 cand 19 picked 3 exec 3 air 3/26 (no: drift 20,
    higher 1, move 29, reach 13) | B planned 28 in 26 cand 22 picked 2 exec 2 air 2/28 (no: drift 18, higher 2, move 29, reach 20,
    value 7)`. So in the sim most passes have a candidate. Most of them are lost on **drift**: a jump contact sits 5–7 studs
    upstream of an on-target pass, more than the 2-stud slack. Picked = executed every time.
- **Step 2, one view builder (`src/shared/BotViewOf.luau`):** BotService's `view()` and MatchSim's `view()` both build each
  bot's `BotView` with `BotViewOf.view` from what each one reads. `busy` = dive / charge / air. `zoneUntil` ≤ 0 → nil, so the game's
  `NetZoneUntil` 0 counts as "no Zone" (it already did for the planner; now the field is equal too).
  - Row (`tests/JumpSetTally.spec`, "live vs sim world"): seed 8402, 6 rallies, `Bot.JumpSet` 1. At **every plan point (68)**, the
    views built the BotService way (stamina value, NetZoneUntil as PlayerStateService writes it, 0 when no Zone, the body's
    air / dive / charge) equal MatchSim's views **field by field**. The planning team's setter gets the **same jump set candidates
    field by field** on both worlds (68 setter checks, 9 candidates).
  - Other rows: tally (dedupe per pass, open pass counted, executed needs air, reasons summed, the exact line); pick `why` table;
    BotViewOf busy / zone table. MatchSim seed 8500, 30 rallies: contacts = `setcontact` events = `touch_Set`, executed = the
    logged jump-set contacts, nested counts (in ≥ cand ≥ picked ≥ exec > 0). Flag 0: in / cand / picked / exec all 0, planned > 0.
  - **Mutations (each fails a row, 4 of 4):** no per-pass dedupe, executed without air, NetZoneUntil 0 kept, busy without charging.
- **Step 3, the cause: not found offline.** Static read of the live path against the sim:
  - Same planner (`BotDriver.replan` → `assign`), same body stepper (`BotDriver.stepBody`), same receive error draw (TouchService
    = MatchSim), same Tune reads (BotLimits off both sides, PracticeDifficulty 1).
  - Stamina is tracked for bots (PlayerStateService `BotAdded`). Live bots don't drain stamina while sprinting (the adapter's
    `stamina` is a no-op), so they have **more** stamina than the sim's bots, not less.
  - The live ball key changes only on touches / bounces / a Stillpoint retime, so there are no extra late replans.
  - No persisted Tune override (TuneService is per server, starts from Config). A-'s note that "the legacy value is nil so
    jumpSetPick never prefers a jump" isn't it: `keeps` is true when the stand's value is nil. The sim picks jumps at SetByTempo 0.

  So the next Studio batch's rally lines decide between (a) and (b):
  - `in` 0 → the gate (flag / human / out of system).
  - `cand` 0 with `reach` / `time` high → the live world or pass shape.
  - `picked` > 0 and `exec` 0 → the executor (b).
  - `air` > 0 with `exec` 0 → the measurement (c).
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/s2/s3def8` → **IDENTICAL**, 32 sets (Config hash only).
  Default hash stays **113b5f36**.
- **Checks:** `lune run tools/check_all` → PASS all 5 (303 s; affected 88 of 207 specs; 908 passed + 1338 cached = 2246; fingerprint
  ecb3ef71ad3d). rojo build ✓.
- **Studio (owed, lane A, R-165 step 4):** Bots6, `Bot.JumpSet` 1, 20+ rallies: copy the last `rally over ... jump sets` line and
  compare it with `lune run tools/match_one 8500 6 40` (sim: about 5 picked / 54 planned, exec = picked). Also count the airborne Set
  poses, and capture one bot jump set if any happen. The engine `parity` scenario (`tools/engine_test --gha parity`) would print the
  same line from Roblox's servers without Studio. B can't dispatch it here: `gh` isn't installed on this clone's PATH.
- **Next:** R-165 step 3 once the numbers are in; otherwise T-129 if still free.

### T-129 — BLOCKED on Q-082 (one recorded regression row); work saved as `coord/coder/wip/T-129-B.patch` (Coder B)
- **Not committed to code:** main can't take a red row and the commit guard (T-113) refuses commits without a passing check, so the whole
  change sits in `coord/coder/wip/T-129-B.patch` (`git apply` it; it applies on 0a1f5de / this commit). The full suite with it: **2248 of 2249**
  pass; stylua / selene / analyze / rojo clean. The only failure is MatchLog's R-070 regression row → **Q-082**.
- **What the patch does:** `Config.Dive.Distance` 14 → **21** (Duration 0.35 kept → lunge starts at 120 studs/s, was 80). TuneList range
  follows the default (×0.25 … ×3 = 5.25 … 63), no widening needed. HUMAN.md republish line (in the patch, so it lands with the code).
- **Dive box / pose / server, numbers (nothing changed silently):**
  - Pose: DivePhases are times, not distances, so the T-106 pancake keys / angles don't change. Root travel at the keys (14 → 21):
    Lunge 0.10 s 6.9 → 10.3, PushOff 10.3 → 15.4, KickRise 11.8 → 17.6, **Contact 0.25 s 12.9 → 19.3 (still 22.9 → 34.3 studs/s)**,
    Land 13.9 → 20.9; the root stops at 0.35 s, before Slide / KickPeak. So the body slides 50 % farther under the same pose timeline. Looks
    faster, not broken; the human should look at it once in Studio.
  - Dive box (Length 5, BoxForward 1.5): per-frame travel at the 120 studs/s peak is 2.0 studs at 60 fps / 4.0 at 30, still under the box
    length. Server touches sweep the rewound path anyway.
  - Server: the A-025 lunge check measures the claim against `DiveMath.predictedRoot` (reads Tune), so it scales. The trailing-copy gap
    grows 8–16 → 12–24 studs (TouchService comment updated). HistoryStamp's root-report limit is Distance / Duration × 1.25 = 75 (was 50).
    The peak-to-limit ratio is unchanged (120/75 = 80/50).
- **Sweep (60 × 4 phases, seeds 8500–8559, `--metrics-only --against` the 113b5f36 tree re-run from a HEAD worktree =
  113b5f36 / 4d8de867 / 0d3d6008 / 68cdc350; `--early-stop default` = sideOut:1.5, kill:2, dig:2 declared up front):**
  - New default hash **6b632273** / a3c5976e / 4ee70d33 / c131b62d.
  - kill 47.5 → **34.0 (−13.5 [−14.3, −12.6])** and dig 36.8 → **49.2 (+12.5 [11.7, 13.3])**: both DIFFERS at look 2 (20 sets).
    Side-out 60.2 → 59.5 (−0.6 [−2.3, 1.0]): no verdict at look 6 (spans 0, not inside ±1.5). First-ball side-out 48.7 → 38.0 (−10.7
    [−12.1, −9.3]); pass quality 0.826 → 0.827. 0 invariant failures, 0 rejected touches, no missing seeds.
  - Rally length (240 sets each): mean 8.0 → 10.2 s, p95 15.4 → 21.7, p99 21.3 → 32.1, **max 40.2 → 62.2**; > 30 s: 11 → 157; **> 60 s: 0 → 2**.
- **Two loosened checks (in the patch, flagged in Q-082 for review):**
  - `MatchSim.MAX_RALLY` 60 → 180 s. The first sweep stopped on seed 8511 phase 2 ("rally running 60.02 s"). That rally and MatchSim.spec
    seed 83001's are real play (83001: 20 spikes, 16 dug by dives), and the live game has no rally limit. With 180, MatchSim.spec's
    stillpoint row passes on its own seed again.
  - `JumpSet.spec` tight-pass row: ≥ 75 % jump sets on passes to a setter waiting at its spot (≤ 2 studs: **11/11** flag 0, **10/11**
    flag 1; at least 8 such passes) + at least one jump set overall, instead of ≥ 50 % of all captured passes (now 12/36; was 13/19). The
    capture got longer rallies: dive pops (y 2.5, vy 55.7) and transition balls with the setter far away (turned down on `move`). The
    jump-set planner reads no Dive value.
- **Re-pins (scene inputs only, each says why in the row):** Dive.spec 14 → 21 / 80 → 120 / half-time > 10.5; HistoryStamp limit derived
  from Config (+ a "21" pin); BotTeam digReach second defender (20, 25) → (14, 30) (the 21-stud reach got there by 0.065 s); MissAudit
  committed_elsewhere goal 20 → 30 studs off (diveReach 16.7 → 23.1); MatchFormat 2v2 seed 2 → 4 (2 ended 2-0; 4 is 1-2); Crn isolation
  seed 34 → 35 (34 had 5 same-server rallies; 35: 8, mutation 4 of 5 differ); MatchLog `match6` seed 8401 → 8445 (no untouched ball in
  12 rallies on 8401–8444 at 21; 8445 has 1; every other row on match6 passes).
- **Checks:** `lune run tools/check_all` with the patch: stylua / selene / analyze ok, test_all 2248 / 2249 (R-070 only). Not committed.
- **Studio:** owed (lane A, after the patch lands): a dive covers ~21 studs, lands, recovers; look at the faster slide under the pose.
- **Next:** apply the patch + Q-082's row choice → full checks → commit `T-129` with this entry's numbers. Until then, T-129 stays claimed
  by B. If Q-082 isn't answered by my next iteration, I'll take the next B item.

### R-165 step 3 — the jump-set gap is closed on A's numbers; the tally now says why a pick isn't executed (Coder B)
- **What A's step 4 decides (STATUS-A, 6129e55):** the live game makes jump sets: 8 picked, 7 executed, 7 airborne of 167 bot sets
  (4.2 %), above R-165's ≥ 2 % bar. `in` and `cand / in` look like the sim's (0.74 / 0.67 live vs 0.85 on seed 8500). The drop is at
  the pick, mostly on **drift**, same as the sim. `air` = `exec` everywhere, so **(c) measurement is ruled out**. Candidates are found,
  so **(a) world is ruled out** (the step 2 row still holds: 68 plan worlds, all equal). The earlier 0 / 101 was not reproduced after
  0a1f5de rebuilt the live view through BotViewOf. Nothing to fix in the planner.
- **What's left is (b)-shaped: one live pick not executed (A picked 3 / exec 2).** The sim never loses one: `tools/match_one` seeds
  8500–8504 × 40 = **23 picked, 23 executed**. The old tally could not say why, so this step makes it say:
  - `JumpSetTally` adds **`lost`** per team. Each picked entry gets its outcome from the team's **first** set contact after the pick:
    `exec` (jump set task, airborne), `ground` (jump set task on the ground), `task` (contact without a jump set task: the jump was
    replanned away). A picked ball that closes with no set contact by the team counts as `none` (another touch, the rally ended). A replan
    of the same ball after its contact keeps the outcome. An open pick is pending, not lost. The line ends with
    ` (lost: ground 1, none 2, task 1)` when there are any. Both worlds print it: BotService's rally line and `tools/match_one`.
  - Order check: the live contact (`BallService.Changed` → onChanged) is recorded before the next Heartbeat's `replan()` sees the new
    trajectory. MatchSim records it before it installs the set's trajectory. So the entry the contact lands on is the set ball's in both.
  - Recording only (no rng, no task change). **Default hash 113b5f36 unchanged** (60 × set from 8500, phase 0, `--metrics-only`,
    0 invariant failures).
- **Rows (tests/JumpSetTally.spec):** a new row covers each outcome: first contact decides, replan after contact keeps it, pending open
  pick, per team, the line. The old line row now ends `(lost: none 1)` (its k2 pick closed with no contact). The MatchSim row (seed 8500 × 30,
  JumpSet 1 and 0) checks **picked = exec + lost + pending** per team. **Mutations (3/3 caught):** `task` folded into exec / ground; a
  replan drops the outcome; the last contact decides instead of the first.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (354 s; step 4 local; cache + affected 81 of 208 specs)`,
  test_all PASS 875 passed + 1383 cached = 2258, rojo ok.
- **Studio (owed, lane A, next batch with Bots6):** 20+ rallies. Quote the rally line's `(lost: ...)` for each team. Any `task` or `ground`
  is a live executor drop. Send it back to B with the rally number. `none` is the ball leaving the setter, not a bug. If `lost` stays empty
  or `none` only, R-165 can close.
- **T-129** is still BLOCKED on Q-082 (WIP in coord/coder/wip/T-129-B.patch). **Next for B:** A-126 split + `Bot.SetByTempo` flip, unless
  Q-082 is answered first.

### T-129 — DONE: dives go 21 studs (was 14), on top of R-166; new default hash bf8c1c09 (Coder B)
- **Change:** the WIP patch (`coord/coder/wip/T-129-B.patch`, now removed) applied as reported in the BLOCKED entry above:
  `Config.Dive.Distance` 14 → **21**, Duration 0.35 kept (lunge peak 80 → 120 studs/s); TuneList range follows the default (5.25 … 63).
  The dive box / pose / server numbers are in that entry; nothing else in the dive changed.
- **A-127 (Q-082), all items:**
  - MatchLog's R-070 row pins `["Dive.Distance"] = 14` ("T-129 / A-127: and with the old 14-stud dive, for the same reason") and its
    name says "seed 8524 frame 1879 at Dive 14 (T-129)". Its assertions are unchanged; the sticky unit rows run at 21.
  - **Contrast row (new):** the scene is one shared `recordR070(noSticky)`. The new row records it again with the test-only
    `BotBrain._noStickyForTests = true` (default false; read only at the `stickyIntercept` call site in the owner auction, never by
    Config / Tune; restored after the recording even on error) and asserts **≥ 1 `miss` with detail `dropped`**. I record twice, no
    replay trick: both rows take 5.1 s together. **Mutation:** the call site ignores the switch → the contrast row goes red (the R-070
    row stays green, as it should).
  - `MatchSim.MAX_RALLY` 60 → 180 s (accepted). **The long-rally counts are now printed** in every sweep / match_stats summary
    (`MatchRecord.report`: `long rallies: > 30 s n  > 60 s n  max x s`, from `rallyTimes`, so `--metrics-only` digests get it too).
    New row in MatchMetrics.spec (two merged summaries → `> 30 s 2  > 60 s 1  max 61.2 s`).
  - `JumpSet.spec` tight-pass row: the "≥ 8 setter-at-its-spot passes" floor is a hard assert next to the ≥ 75 % share, plus ≥ 1 jump
    set overall. **Mutation `Bot.JumpSet` 0 in `jumpOn`:** both flag rows go red ("tight passes jump set: 0 of 36" / "0 of 23").
  - HUMAN.md line carries A-127's plain-words sentence (rallies 8 → 10 s, kill 47 → 34 %, the tuning menu changes it live).
- **Hash order:** C's R-166 (f535f8b, default **32ea16e8**) landed first, so this re-ran the phase standard against it. Baseline
  re-run at 690fdfb in a worktree (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --metrics-only`, phase 3 by
  `--resume` after a timeout): 32ea16e8 / 71d4de42 / 507a7e8e / f73015c5. T-129: `... --against <that> --early-stop default`
  (sideOut:1.5, kill:2, dig:2 declared up front):
  - **New default hash bf8c1c09** / 0c40e0d3 / 495524fe / 4c84575f (the earlier 6b632273 was on 113b5f36, before R-166).
  - kill 47.5 → **33.8 (−13.7 [−14.4, −13.0])**, dig 37.0 → **49.3 (+12.4 [11.6, 13.1])**: both DIFFERS at look 2. Side-out
    60.4 → 58.9 (−1.5 [−3.0, 0.0]): **no verdict** at look 6 (final RCI [−3.4, 0.4] spans 0 and leaves ±1.5). First-ball side-out
    48.8 → 37.3 (−11.5 [−13.0, −10.1]); pass quality 0.826 → 0.827. Same picture as the pre-R-166 run (side-out −0.6 there).
  - Long rallies (240 sets): > 30 s 157, **> 60 s 1, max 60.1 s** (pre-R-166 run: 157 / 2 / 62.2). s/rally 10.2 (was 8.0).
- **Checks:** `lune run tools/check_all` after the rebase onto 690fdfb → **PASS all 5 (585 s)**, test_all PASS 2268 (1510 + 758 cached),
  stylua / selene / analyze / rojo ok.
- **Studio (owed, lane A, A-127):** a ~21-stud dive lands and recovers (look at the faster slide under the pose); T-128's net row at
  the 120 studs/s peak: dive straight at the net from 1, 3 and 5 studs at 60 (and 30 fps if the harness can cap it) → root stays on its
  side, no pass-through, no bounce > 0.5 stud.
- **Next for B:** A-126 dig-by-attack-quality split + `Bot.SetByTempo` flip, on this default (bf8c1c09).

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

### R-172 — FIXED: the root-report bound uses the dive lunge's peak, read live from Tune (Coder B)
- **Fix (one function, as specified):** `HistoryStamp.horizontalSpeed()` = `max(Tune.get("Movement.SprintSpeed"), 2 · Tune.get("Dive.Distance") /
  Tune.get("Dive.Duration"))`. That is the ease-out lunge's peak (= `DiveMath.lungeSpeed(0)`) instead of its average. It requires Tune, not DiveMath.
  `RootReportService.limits()` is already built on every call, so a live `Dive.Distance` change carries through. Default bound
  60 × 1.25 = 75 → **120 × 1.25 = 150 studs/s**. No other change.
- **Rows (HistoryStamp.spec, 3 new + 2 re-pinned):**
  - (1) the Config row pins `L.maxHorizontalSpeed` = **150** and `horizontalSpeed() == DiveMath.lungeSpeed(0)`. The plausibility row's
    "dive lunge step" now uses the peak step, 2·D/T·(1/60).
  - (2) **lunge replay** (`replayDive`): sprint at 24.4 for 0.2 s, then `DiveMath.lungeOffset`, then 0.2 s at rest. It is drawn at 30 / 60 / 144 fps,
    with reports paced by `HistoryStamp.nextSend` at min(fps, 60) Hz. The dive starts on a frame or half a frame after one. The server history is the
    same samples, and every report goes through `HistoryStamp.offer`. Result: **0 drops, 0 fallbacks** in all 6 cases, with ≥ 20 reports offered in each.
  - **Mutation row** (the old D/T bound = 75 in the same replay at 60 Hz): ≥ RootReportMaxFails drops + ≥ 1 fallback (red, as asserted).
  - (3) **Tune row:** `Dive.Distance` 42 gives a bound of **300**. It is back to 150 after `withOverrides`, and the replay at 42 also gives 0 drops / 0 fallbacks.
  - **Source mutation:** I put the `2 ·` back to `D / T` in HistoryStamp. 4 rows went red (Config, plausibility, replay, Tune), then I restored the line.
- **`--same` on bf8c1c09:** `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/t138base0` → **IDENTICAL**, 32 sets
  bit-identical. Bots send no root reports, so no sim decision moves.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (82 s; affected 28 of 213 specs). test_all PASS: 299 passed + 1993 cached =
  2292. stylua / selene / analyze / compile_gate / rojo ok.
- **Studio (owed, lane A; A has claimed the before-fix stats baseline):** the RootReportService `stats` deltas (`fails` / `fallbacks` / `dropped`)
  over 5 sprint dives at lag 0 and 0.1 should now be 0. If lag 0.1 shows **untrusted** drops (the server copy is more than RootTrustDistance 14 behind a
  120 studs/s lunge), report the counts. The Architect decides that (a dive allowance, not a bigger trust distance). After this row the human can
  republish T-129 (HUMAN.md hold).
- **Next for B:** A-126 dig-by-attack-quality split + `Bot.SetByTempo` flip, on bf8c1c09.

### A-126 item 1 — dig-by-attack-quality split: the rule FAILS (2 buckets, the outside), `Bot.SetByTempo` stays 0 → Q-085 (Coder B)
- **Tool (no sim change):** `tests/DigSplit.luau` + `tools/dig_split <flag0-dir> <flag1-dir> [--margin]`. It puts every accepted non-serve
  Spike into 8 buckets: hit y (< 16.5, 16.5–18, 18–19, ≥ 19) × full-charge jump (the hitter's last `attack` decision in the possession window has
  `jumpCharge` 1; this is KillTable's window, widened to every spike). Per bucket it prints n, mean |v0|, dig / kill / block for both arms and the
  flag 1 − flag 0 dig with a **paired, match-clustered bootstrap 95 % CI**. That CI uses 2000 draws and a fixed-seed LCG on the high bits; the low
  bits cycled with period 2, and mutation M4 caught it. Then it applies **A-126 item 2's rule**: every bucket with n ≥ 200 in both arms passes if its CI is not wholly below −(the
  `--early-stop default` dig margin, 2). For each failing bucket it also prints the same paired comparison by the set's option and by speed band
  (below cap − 10 / up to the cap / at the cap 140), plus each arm's option × tempo mix. Exit 0 pass / 1 fail / 2 usage.
- **Rows (`DigSplit.spec`, 6):** bucket cuts (lower edge inclusive) + names; the plan window (a plan at the pass counts, a stale one
  doesn't and counts as no-plan, a half charge is not full, an overpass window starts at the other team's touch), outcomes, speed, serve
  excluded; totals = `MatchRecord.summarise`'s attacks / digs / kills / block touches; compare (a 10-pt drop with n 400 fails at a
  zero-width CI; a 1-pt mixed drop passes with the estimate inside its CI; the result reproduces; n 190 is reported but not judged; an empty bucket is nan / "-");
  per-attack labels (option x tempo, "unlabelled set", "no set", another setter's plan → "none") + regroup; arms pair by seed, not by order.
  **Mutations (7 of 7 fail a row):** window = only the touch before the spike, pair by order, judge regardless of n, unpaired resampling,
  cut exclusive, label ignores the plan's setter, regroup keeps unkeyed attacks.
- **Run** (this tree; seeds 8500–8559, 60 × set, phase 0, full logs): flag 0 = **bf8c1c09** (the default, reproduced), flag 1 =
  **ec2b002c**. Both have 0 invariant failures and 0 rejected touches. The bucket totals equal the sweeps' numbers (8163 / 5748 attacks, dig 49.6 / 45.1, kill
  33.8 / 48.8). Flag 0 against itself: 0.0 in every bucket, PASS.
  - Judged buckets: < 16.5 not full **+10.0** [+4.7, +15.6] pass; 16.5–18 not full −3.1 [−6.3, +0.0] pass; **18–19 not full −26.1
    [−33.8, −17.6] FAIL** (n 282 / 455); **≥ 19 full −11.3 [−15.7, −6.8] FAIL** (n 456 / 3215). The other 4 buckets have n < 200 in an arm.
    The full table is in Q-085.
  - **Which option:** the outside in both. 18–19 not full: outside 86.3 → 42.7 (−43.7). ≥ 19 full: outside 61.0 → 29.7 (−31.3). The pipe is
    **+9.6** [+1.7, +17.0], the only option with n ≥ 200 in both arms.
  - **Speed is bimodal:** a spike is at the 140 cap or below 130 (a tired hitter's power-scaled spike); none fall between. At the cap, 18–19 not full is −7.3
    [−16.1, +2.6] and ≥ 19 full is **+31.7** [+29.6, +33.5] (flag 1's capped spikes are dug more). The failing buckets are mostly
    composition: flag 0's are about half slow spikes, which get dug. The one equal-speed cell that fails is ≥ 19 full × slow, −13.2 [−20.1, −6.4],
    where flag 1 gets 36.5 % block touches vs 8.8 %.
- **Decision per A-126 item 2:** FAIL → **Q-085** with the table, which bucket and which option; **the flag stays 0**, and Config / TuneList are unchanged.
  Q-085 proposes re-judging at equal spike speed (at the cap / below), then the item 3 flip; the other path is to fix the slid Medium
  outside first.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (134 s; affected 18 of 214 specs; 196 passed + 2105 cached = 2301;
  fingerprint ea7688435e4f). stylua / selene / compile_gate / analyze / rojo ok. Default hash unchanged (bf8c1c09; tests / tools only).
- **Studio:** none needed (offline tool). The T-096 step 3 look stays in A's owed list.
- **Next for B:** the Q-085 answer (the flip, or the outside fix), else the next `[B]` item in the order line.

### R-168 — FIXED (Coder B)
- **Why B took it:** B's lane is waiting. A-126 is on Q-085, and R-172 needs the Architect's dive-trust decision after A's 19e79a9 rows.
  R-168 was lane C's next unclaimed item, C was on A-124 (b), and the fix needs no Studio and no bot files. Claimed in 4f78506.
- **Client (class C):** before it predicts a serve hit, the client now runs the server's rule. The pure
  `TouchMath.serveFootFault(tossKind, rootX, lastGroundedX, side)` checks the floater's root X now with `Court.behindBaseline`, the same
  check TouchService `serve` makes. For a spike or feint on a JumpToss it uses the last grounded X with `jumpServeFootFault`. Any other
  kind returns nil. `TouchMath.servePrediction` turns that into "hit" or "fault" plus the drop (`BallSim.faultDrop(old, landTime,
  clientTime)`, the server's call). The drop is nil at or past the toss's landing (R-122).
  ActionController `predictServeFault` runs only on our own toss and never on the practice ball. `fireServe` and `fireSpike` call it before
  `buildServe` / `buildSpike`. On a fault the client draws the drop (`BallRenderer:PredictFaultDrop`: kind Toss, **no toucher** so a second
  LMB press can't treat it as "our toss", no contact thump), shows a local **"Foot fault"** toast, logs `[NET] Foot fault predicted
  (root x, last grounded x)`, and still sends the touch. A faulted jump serve also skips the stamina note, because the server faults it before spending.
  The client's grounded X is carried every frame in `stepBuffers` (`carryGroundedX` on `airborne()`) and resets in `DropAll` (new character).
- **Server (beyond the review's text, so please check it):** `ServeService:Fault(player, reason, x, at?, requestTime?)` now drops the toss at
  the hit's **judged time** `min(t, now)` and echoes `requestTime = request.clientTime`. Both TouchService foot-fault sites pass them.
  **Why:** with the old drop at the server's receipt, the client's drop from clientTime is off by v × one-way at the reply. The toss
  falls fast at the hand, so the measured error is **0.641 / 0.895 / 1.391 studs at one-way 1/30 / 0.05 / 0.1 s**, over the 0.5-stud
  target. The reply also came as "(another touch won)". Dropped at t and echoed, the server's drop is our own answer, and the error is **0**.
  R-122 still holds (`faultDrop` unchanged). The landing test now uses the judged time: a fault judged before landing but received after
  it drops from above the floor. A server accept (the client was wrong) is still our answer and blends to the served path. Any other reject
  cancels back to the toss.
- **Rows (`tests/ServeFaultPredict.spec`, 5):** (1) decision table: behind / on / inside the line on both sides, the review's x −50,
  never grounded, jump serve root vs grounded X, non-serve kinds, each matched against the server's rule. (2) Jump take-off at −3 … +3 frames
  around the baseline crossing at 30 / 60 / 144: the last grounded X is the frame before take-off, the client and server carries agree, and it is a fault iff
  that frame is inside. (3) `servePrediction`: inside → drop from rest at clientTime with Toss gravity (= `dropAt`); behind → hit; at
  landing → fault, no drop; jump inside / behind; not a serve → hit. (4) Reconcile: judged drop 0 stud; old receipt drop > 0.5 at 1/30,
  0.05 and 0.1 s. (5) Source rows: fireServe / fireSpike guard the build, the helper uses the plan, drop, toast and practice skip,
  stepBuffers carries the X, PredictFaultDrop has kind Toss / no toucher / no feedback, the server drops at `min(at, now())` and echoes,
  and both TouchService sites pass `t, request.clientTime`.
  **Real mutations (4 of 4 fail a row, then restored):** floater rule off → rows 1, 3, 4; drop one frame late → rows 3, 4; server drop at
  receipt → row 5; fireServe unguarded → row 5. `ClockLint` BallRenderer `os.clock(` allowance 5 → 6, with the reason (PredictFaultDrop's sentAt).
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (97 s; full: 215 of 215 specs, 294 passed + 2012 cached = 2306;
  fingerprint 1b966e7dad98). stylua / selene / compile_gate / analyze / rojo ok. **Hash unchanged** (bf8c1c09): MatchSim has its own foot
  fault (`faultRally`), and the shared change only adds new TouchMath functions.
- **Studio (owed, lane A):** the R-122 row again at `IncomingReplicationLag` 0.1 (floater hit from x −50). Expect `[NET] Foot fault predicted`,
  a "Foot fault" toast, then `Reconcile Toss: correction ≤ 0.5` (expected ~0) **without** "(another touch won)", and no 31-stud snap. Also a
  jump serve taken off inside the court (same lines) and a legal serve from behind the line (unchanged: `Reconcile Serve`). Input lock on.
- **Next for B:** the Q-085 answer, or the Architect's R-172 decision, else the next `[B]` item.

### R-172 step 2 — FIXED: root reports on an accepted dive's lunge path are trusted (A-025-style allowance) (Coder B)
- **Fix (as the 7:10 AM decision specifies):**
  - Pure `DiveMath.lungeTrustPoint(clientTime, diveAt, diveDir, start)` = `predictedRoot(start, diveDir, clientTime − diveAt)` while
    0 ≤ elapsed ≤ Tune `Dive.Duration` + `Net.MaxRewind` (0.6 s), else nil (any nil input → nil).
  - `HistoryStamp.offer(…, flags, lungePoint)`: the trust test passes within `RootTrustDistance` of the server history **or** of
    `lungePoint`. Plausibility (the 150 bound) is unchanged and runs after it. New pure `HistoryStamp.diveStart(state, diveAt, limits,
    serverRoot)` = the accepted report at diveAt (`rootAt`), else the server's sample.
  - `RootReportService.onReport`: `t = min(clientTime, now)`. The lunge point comes from the dive (diveAt, diveDir) and diveStart, and is
    passed to `offer`. **Deviation from the spec's wording:** RootReportService does not `require` PlayerStateService, because
    PlayerStateService → RoleService → RootReportService would be a require cycle. TouchService injects both lookups instead, the same way it
    injects SetServerHistory: `SetDiveOf` (= `PlayerStateService:GetDive`) and `SetServerRootAt` (= `serverSampleAt(player, t)`, the
    sample A-025's `lungeRoot` uses). No new remote and no new Config value.
  - **Stats (A's proposal):** a per-player `dropReasons` table counts every drop by reason, including `rate` / `malformed`. The `stats`
    bridge returns a copy of it.
- **Rows (HistoryStamp.spec, 6 new; 23 / 23 pass):**
  - (1) **helper table:** elapsed −0.01 → nil, 0 → the start, 0.175 → ¾ of 21, Duration and Duration + MaxRewind → the end point,
    +0.01 past → nil. nil diveAt / dir / start → nil. The window follows a live `Dive.Duration`.
  - (2) **A's scenario:** sprint 27 studs/s for 0.7 s, then the 21-stud lunge plus 2 studs of carry, the root at the dive height, then
    recovery. Rendered at 30 / 60 / 144 fps × 2 start phases. The server copy is the same path delayed by 0.10 / 0.25 / 0.35 s, recorded at
    60 Hz. Reports go out at min(fps, 60) Hz and arrive 1/60 or 0.1 s later. The start comes from `diveStart` (the service's glue), and the
    dive is known only from its arrival. Result: **0 untrusted, 0 implausible, 0 drops of any reason, 0 fallbacks** in all 18 cases.
    Probe numbers: the server copy trails the report by up to 20.5–21.4 studs; where that trail is over 14, the report is ≤ 2.14 studs from
    the lunge point (the carry).
  - **Mutation (no lunge point, same replay):** at delay 0.25 / 0.35 the counts per dive are 13 / 15 untrusted + 2 fallbacks at 60 Hz,
    7 + 1 at 30 Hz and 14 / 16 + 2 at 144 Hz (red, as asserted). That matches A's Studio baseline (9–22 untrusted, 1–3 fallbacks per dive).
  - (3) **forged:** a report 15 studs perpendicular to the path at elapsed 0.2 → `untrusted`. The same path point at 0.2 → trusted.
    On the path at 0.7 s → no allowance; it is judged by the normal rule (untrusted while the copy is 21 back, accepted once it has caught up).
  - (4) **start fallback:** with no report, before the oldest report, or with the newest report too old for diveAt → the server's sample.
    A report at diveAt → that report, interpolated between reports.
  - **Wiring row** (source, comments stripped): `offer` gets `lungePointOf(player, state, t, l)` with `t = min(clientTime, now)`,
    diveStart and lungeTrustPoint are used, there is no PlayerStateService require, `countDrop` covers rate / malformed, `stats` carries
    dropReasons, and TouchService calls SetDiveOf + SetServerRootAt. **Source mutation:** the service passing `nil` makes this row red
    (restored).
- **`--same` on bf8c1c09:** `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/t138base0` → **IDENTICAL**, 32 sets
  bit-identical (bots send no reports). The Config-hash note (eb4c022c vs fc9208e1) comes from Config lines other commits added since T-138;
  play didn't change.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (130 s, affected 107 of 216). After the rebase onto C's A-124 (b) /
  T-097 gate commits, I re-ran it → **PASS all 6 checks** (430 s, affected 108 of 217). One earlier run failed: BlockLeanRemote's R-088
  wiring row expects `state.dropped += 1` right before `showLean(player, false, nil)`, so `countDrop` now comes after showLean.
- **Studio (owed, lane A):** A's 19e79a9 setup, 5 sprint dives at lag 0 and 5 at lag 0.1, placement teleports excluded. Use the `stats`
  bridge's new `dropReasons`. Expect **0 untrusted / 0 implausible / 0 fallbacks** per dive window. Then R-172 closes, and T-129 can be
  accepted and republished.
- **Next for B:** A-130 (re-run the dig split on seeds 8600–8659 with a speed band and unblocked attacks; flip only if it passes).

### A-130 — dig split re-run on fresh seeds (16 buckets, unblocked attacks judged): the rule FAILS (2 buckets), `Bot.SetByTempo` stays 0 → Q-087 (Coder B)
- **Tool (no sim change):** `tests/DigSplit` gets A-130's third axis, the speed band `|v0| ≥ SPEED_CUT 135` (lower edge inclusive), so
  16 buckets. `cells` now hold only attacks with **no block touch** (the judged population). Block-touched attacks go to a new
  `blocked` table with the same 16 buckets; cells + blocked still equal the sweep's totals. Each attack also records `slid` (its set's
  `setplan` had `slide` > 0 and the same setter). New `DigSplit.blockReport` prints each bucket's block-touched n, share and dig after
  the block touch, plus the overall block-touch share per arm. `tools/dig_split` prints that table and A-130 item 5's row (the outside
  at y ≥ 19 full, flag 1's outside × Medium split slid / not slid / other tempo). It also prints the per-option breakdown of each failing
  bucket, over unblocked attacks only. The speed-band breakdown is gone because speed is now an axis. The rule line reads "A-130 rule".
- **Rows (`DigSplit.spec`, 7 / 7):** the bucket row adds 134.99 → 8, 135 → 16, nil → below, and the 16 names. The window row's
  block-touched attack sits in `blocked`, and no judged cell holds a block touch. Totals sum cells + blocked = `MatchRecord.summarise`.
  New A-130 row: speed from |v0| at 140 / 135 / 134.9, a slid vs an unslid outside × Medium, a block-touched attack dug after the block,
  the block report's row and overall share line, and compare judging only unblocked cells.
  **Mutations (4 of 4 fail a row, restored):** cut exclusive (`>` 135), block-touched attacks judged, slide ignored (`>= 0`), speed axis
  off.
- **Run (A-130 items 1–4, as declared, no re-cut):** seeds 8600–8659, 60 × set, phase 0, full logs, tree c40471d. Flag 0 report hash
  **76794787**, flag 1 **bbfdda48**. Both have 0 invariant failures and 0 rejected touches. Attacks 8231 / 5797, dig 49.2 / 44.1, kill
  34.0 / 49.9, side-out 60.2 / 73.0.
  - **FAIL:** y ≥ 19 full < 135 **−20.4 [−25.8, −14.9]** (n 284 / 422). 16.5–18 not full ≥ 135 **−15.2 [−19.0, −11.4]** (2434 / 757).
    These are the only two buckets with n ≥ 200 in both arms.
  - **Why (information):** the second failure is composition. Inside that bucket the opposite passes (−4.7 [−10.3, +1.4]), the
    outside is −7.5 (n 144), and the middle is +19.8. Flag 1's mix is mostly middle × Quick, which gets dug 31 %. The first failure is
    the pins: outside −29.3, opposite −27.1, pipe +1.2, at the same height, jump and speed. Mean flight is 0.357 vs 0.280 s.
  - **Item 5:** at y ≥ 19 full, the outside is dug 64.6 (flag 0, n 113) vs 30.8 (flag 1, n 1189). Within flag 1, the slid Medium outside
    is dug 28.5 (804) and the unslid one 23.8 (63), so **the slide is not the cause**.
  - **Block touches:** 22.6 % (flag 0) vs 11.9 % (flag 1) overall. Only y ≥ 19 full < 135 repeats the 8500 run's pattern: 31.4 vs 7.8 %.
- **Decision per A-130:** FAIL → **Q-087** has the table and a proposed cause task (the Medium pin: landing XZ, flight time, and the
  defence's read of a Medium set). **The flag stays 0**, Config and TuneList are unchanged, and there is no flip commit.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (145 s; affected 17 of 217 specs; 197 passed + 2130 cached = 2327;
  fingerprint ca1975f37729). stylua / selene / compile_gate / analyze / rojo ok. Default hash unchanged (bf8c1c09); this changes tests and tools only.
- **Studio:** none needed (offline tool).
- **Next for B:** **R-175** (minor, placement fallbacks), then the T-140 / T-141 bot re-baseline once C lands them, or the Q-087 answer.

### R-175 — FIXED: a server placement restarts the root-report history at the placed root and drops the old-spot reports uncounted (`pre_placement`), so it costs no fallback (Coder B)
- **Pure (`HistoryStamp`):** `place(state, cframe, now, oldSpots)` resets the history and seeds the placed root as an accepted
  report at `now`. It also opens a placement grace, `{ at, root, oldSpots }`. The old spots are the caller's pre-move server root
  plus the newest accepted report. `prePlacement(placement, clientTime, pos, now, limits)` returns true in two cases. Case 1: the
  report is stamped before the placement. Case 2: it arrives within the grace (`now ≤ at + Net.PlacementGrace`, new **0.6 s**) and
  is within RootTrustDistance of an old spot but not of the placed root. `offer` drops such a report as **`pre_placement`**, which
  doesn't count as a failure, so it never causes a fallback. The grace closes on the first accepted report (the client's move has
  landed) or when the window ends. `reset` (respawn, fallback) clears it. Once the grace is closed, an old-spot report goes
  through the normal trust check.
- **Wiring:** `RootReportService:Placed(player, cframe, now, from?)` replaces `Reset` in both server teleports:
  `PracticeService.place` (auto positions at each rally start, the side swap, the serve spot) and `RoleService`'s park. Both capture
  `from = root.Position` before `PivotTo`. `Reset` is left only for CharacterAdded. `dropReasons` in the stats bridge now shows
  `pre_placement`.
- **Rows (`HistoryStamp.spec`, 29 / 29, 6 new):** Config row (PlacementGrace ≥ A's measured 0.4 s and ≤ HistorySeconds). Placement
  stream at 30 / 60 / 144 fps × stale 0.1 / 0.25 / 0.4 / 0.5 s × delay 0 / 0.1: the in-flight reports and the old-spot reports are
  all `pre_placement`, with 0 untrusted / implausible / accepted, 0 fails and **0 fallbacks**. `rootAt` reads the placed root
  meanwhile, every new-spot report is accepted, and the grace is closed. Forged rows: after the client reports the new spot at
  P + 0.2 (one RTT at lag 0.1), an old-spot report is **untrusted** and counted. With no new report, an old-spot report after the
  grace is untrusted. A third spot inside the grace is untrusted. The old spots include the newest report when the caller passes none.
  `prePlacement` table: the edges at the grace end and at the trust distance ±0.01, plus an old spot inside the placed root's trust
  distance. Mutation row: the old reset-only teleport with the server copy at the new spot at once gives ≥ 14 untrusted and ≥ 2
  fallbacks, the same as A's Studio row. Wiring row: `from` is captured before `PivotTo`, `Placed` is called after it, and `Reset` is
  called only in CharacterAdded.
  **Source mutations (4 of 4 fail a row, restored):** `pre_placement` counted, grace not closed on accept, no grace end, no
  stamped-before rule. `BotLimits.spec`'s every-Net-number-listed row gets `Net.PlacementGrace` 0.6 (player side, not a bot limit).
- **Hash:** unchanged. The sim doesn't read HistoryStamp / RootReportService (bots never report).
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (101 s; 198 passed + 2135 cached = 2333; fingerprint 6ddc98f5f178). After the rebase onto A's 71e387a (PerfProbe), I re-ran it → **PASS all 6 checks** (56 s; 82 passed + 2261 cached = 2343; fingerprint 5e28f5559879).
  The first run (the whole suite, since Config changed) failed only BotLimits' listed-Net row, which is fixed above.
- **Studio (owed, lane A):** a rally start with auto positions and a side swap, at lag 0 and lag 0.1. Read the `stats` deltas over
  [placement, +1 s]. Expect **0 untrusted / 0 fallbacks**, with the stale reports under `dropReasons.pre_placement`.
- **Next for B:** the T-140 / T-141 bot re-baseline once C lands them, or the Q-087 answer.

### T-139 suspects 6 / 7 — server per-frame churn removed, behaviour-neutral (Coder B)
- **Why now:** B's queue (8:19 AM order) is T-140/T-141 re-baseline → A-130 rule re-run, and C has not landed T-140/T-141 yet (no claim or
  commit when I started). Suspects 6 / 7 were B's next item that needs no C work and no Studio, so I did them first.
- **Suspect 6 (`deliver` / `deliverReal`, BotLatency):**
  - New pure `BotLatency.due(q, now)` checks whether the queue head is due. `deliver` checks every bot first and returns before it
    builds any table, the three closures or `deliverPass`'s sort when nothing is due (most frames).
  - In a frame where something is due, a bot with nothing due gets the frozen shared `BotLatency.NONE` instead of a fresh empty drain.
  - `deliverReal` skips a bot whose real-time queue has nothing due, so no empty table per bot per frame.
  - `deliverPass` returns at once on all-empty input (no `one` closure, `firsts` / `rest` tables or sort).
- **Suspect 7 (`sendAction`):** the `"{sprinting}|{stance}|{blocking}|{pose}|{floor(charge*10)}"` string built per bot per frame is gone.
  `BotLatency.actionChanged(last, ...)` compares the 5 fields against a record kept on the body and updates it in place. It makes the same
  decision as the old string compare, including the odd cases: the first call always sends, and `-0` ≠ `0` and NaN = NaN, as the old
  `tostring` keys did. `Body.lastAction` is now a `BotLatency.ActionKey`. No new top-level local in BotService (compile gate headroom unchanged).
- **Rows (`tests/ServerChurn.spec`, 5):**
  1. `due` is true exactly when `drain` would return something. Checked at 2 probes per frame over 1200 frames (both outcomes covered),
     plus the exact-due edge (due at `decidedAt + latency`, not 1e-9 before).
  2. Gated delivery matches the old delivery: same messages, frames, order and contested drops over 8 seeds × 1800 frames, 4 bots,
     mixed latencies incl. 0 and lowered ones. Drops are covered.
  3. An empty `deliverPass` (NONE + {}) calls no callback. NONE is frozen and empty. A NONE next to a real drain is read-only.
  4. `actionChanged` matches the old key-string decision over 20 seeds × 600 frames (incl. `extra`, -0, NaN, tenths edges), plus edge
     rows.
  5. Source wiring: early return before `local drained`, NONE for not-due bots, `deliverReal` skip before drain, no key string in
     `sendAction`.
- **Mutations (each caught):** `due` with `<`; plain `==` bin compare; no NaN rule; no `set` flag (caught by the blank-record edge row I
  added after it first survived); no early return in `deliver`.
- **Hash:** unchanged (bf8c1c09). Neither tests/MatchSim nor the sim tools read BotLatency or BotService's delivery path, so `--same` was
  not needed.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (82 s; 357 passed + 1994 cached = 2351; affected 36 of 220 specs;
  fingerprint c50c4e6db0d5). BotLatency.spec 13 / 13.
- **Studio:** owed (lane A), optional. Step 2's server probe (`BotService.heartbeat` mean / max) shows the before / after when Rojo is back.
- **Next for B:** the T-140/T-141 re-baseline once C lands them, then the A-130 rule re-run on seeds 8700–8759.

### T-139 server suspects 2 / 3 — measured offline: the new-ball replan on a Set is a 40–65 ms server frame, once per rally (Coder B)
- **Why this:** B's lane is waiting on T-140 / T-141 (C). The 8:25 AM order moved A to the client pose path and gives A server items 2 / 3 / 9
  "only if B hasn't covered them", so I took the server bench for 2 / 3. A's 114a255 claim keeps the client half. No gameplay change.
- **New:** `tests/ServerBench.luau`, a pure timing tally. `wrap` passes all arguments and results through and records inclusive ms plus heap
  KB per call. A shrinking heap counts as `gcHit`. Only top-level calls add to the frame total. It also has `endFrame`, which keeps the 10
  worst frames with their top 3, and `install`, which wraps the target list and returns an undo.
  `tools/server_bench [seed] [rallies] [teamSize]` runs one practice MatchSim match with recording on, as live, over these targets:
  - BotDriver: replan / commitCheck / intentTick / blockReaim
  - BotBrain: assign / targets / attackAim / commitDefence / intentTick / blockReread / serveTask
  - BallSim.plan, MatchLog.encode, StillpointMath.prepare

  BotViewOf is frozen, so it is not wrapped; replan minus assign covers the world build. Live BotService runs the same BotDriver / BotBrain
  code.
- **Numbers (6v6, 20 rallies, seeds 1 / 2 / 3, Lune with native codegen as the test Loader uses):**

  | | seed 1 | seed 2 | seed 3 |
  |---|---|---|---|
  | worst frame (ours) | 56.9 ms | 62.7 ms | 65.4 ms |
  | frames > 8 ms | 43 | 43 | 51 |
  | frames, our p99 | 3.7 ms | 3.3 ms | 3.6 ms |
  | `BotDriver.replan` max | 56.9 | 62.6 | 65.4 |
  | `BotBrain.assign` p99 / max | 36.1 / 38.4 | 42.1 / 42.4 | 38.8 / 52.4 |
  | `BotBrain.assign` KB p99 | 1833 | 1845 | 2290 |
  | `BotBrain.targets` mean / max | 12.2 / 19.4 | 12.6 / 20.8 | 12.2 / 20.7 |
  | `BotBrain.attackAim` mean (aim commit, suspect 3) | 9.3 | 11.0 | 9.6 |

  Every one of the 10 worst frames per seed is `BotDriver.replan`. Everything else is small: MatchLog.encode is 0.03 ms (max 0.27),
  BallSim.plan 0.02 ms, commitDefence 4 ms, serveTask 2.6 ms, blockReread 0.6 ms.
  **Interpreted** (Loader codegen off, a temporary local edit, reverted; the live server has no `--!native`, so this is closer to live): seed 1 worst
  frame **104 ms**, assign max 80 ms, targets mean 17 ms (max 53), attackAim max 55 ms.
- **Where in assign** (`.tmp` split, seeds 1–3, 580 calls). By ball kind and team, where "own" means the toucher's team:

  | ball / team | mean ms | calls > 8 ms |
  |---|---|---|
  | Set-own (attack planning) | 23.4 | 78 of 80 |
  | Set-opp (defence / block planning) | 10.1 | 67 of 80 |
  | Serve-opp | 7.0 | 5 of 29 |
  | Spike-opp | 5.2 | 1 of 31 |
  | the rest | < 3.5 | |

  In calls over 8 ms, the nested `targets` is 29 % of the time: one call of 10–20 ms inside Set-own. The other ~16–24 ms is BotBrain's
  local planning, which can't be wrapped from outside.
- **Reading:** suspect 2 is **confirmed and is the server's largest spike**. On every set, one Heartbeat runs both teams' assigns
  (23 + 10 ms native, ~1.6–1.8× that interpreted) and allocates ~2 MB. It is over T-139's 30 ms server finding line. It is the **world build**
  part of suspect 2 that is cheap, not the planner. Suspect 3 (the aim commit) is a second, smaller burst: 9–11 ms native, up to 55
  interpreted, once per attack.
  A server-only stall would freeze replication (bots and ball pause), not the client's whole screen. So it is probably not the human's stutter.
  It is still worth fixing.
- **Rows (`tests/ServerBench.spec`, 6):**
  1. The wrapper passes all arguments and results through, incl. nil holes (`select("#")`).
  2. Nested calls are inclusive per name, and the frame counts the outer call only.
  3. A heap shrink is a `gcHit`, not a negative KB sample.
  4. Worst frames are sorted, capped and keep their top 3, and empty frames are not kept.
  5. patch / install undo restore the originals, and a frozen module is refused.
  6. **A 3-rally 6v6 match with every target wrapped gives the same stats and the same MatchLog event log** as the plain run.
- **Mutations (each caught):**
  - A `:: any` cast on the wrapper's tail call truncates results to one value. It was my first version; rows 1 and 6 failed, and the event
    log differed.
  - Nested calls added to the frame (row 2).
  - No gcHit rule (row 3).
- **Hash:** unchanged. No src change; tests/MatchSim untouched.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (86 s; 196 passed + 2161 cached = 2357; affected 17 of 221 specs;
  fingerprint 8803ef1ce239).
- **Studio:** owed (lane A), optional. Step 3's server probe (`BotService.heartbeat` max on set frames) should show the same spike live.
- **Next for B:** the T-140/T-141 re-baseline as soon as C lands them; it moves the hash, so it goes first. If C is still working on them, the
  proposed fix is behaviour-neutral speed in the Set planning, checked by `--same IDENTICAL`. It covers allocation in `BotBrain.targets` (~275 KB
  per call) and in the Set-own / Set-opp local planning, split with in-file timers first. I won't spread the two teams' assigns over frames,
  because that changes bot timing.

### R-176 — FIXED (step 1, behaviour-neutral): the Set replan's worst server frame 39–43 → 14–16 ms native, 94 → 32 ms interpreted; `--same` IDENTICAL (Coder B)
- **Order note:** R-176 says "after T-140 / T-141". C hasn't landed them yet. Step 1 is behaviour-neutral (`--same` IDENTICAL), so it
  doesn't depend on the hash. I did it now on the current default and will re-bench on the new default when T-140 / T-141 land. Step 2
  (spreading the two teams over two frames) was **not** built, since step 1 reached the target.
- **Split first:** in-file timers and counters, 6v6 seeds 1–3, per Set-own assign:
  - ~23k `BotBrain.rise` calls, each reading the float window / cut from Tune again (~100k `Tune.get`)
  - ~650 30-step bisections, about half of them ending in an air time below `minTau` that is then thrown away
  - one full `BotBrain.targets` (225 cells built, sorted) only to read `list[1].margin` for the Stillpoint choice
  - per-step `Vector3` work after the contact time, on steps that then fail a plain-number check

  Set-opp: `blockTopAt` re-reading the launch speed / air time per lane, and every opponent's read scan sampling the same set positions again.
- **Changes** (BotBrain, BotTeam; each returns what the old code did):
  1. **Attack scan:** `attackCtx(running)` reads each charge's vy0 / apex time / apex rise, the window / cut and the Tune values once
     per scan. The bisection calls `JumpMath.riseAfter` with those numbers (`risingTimeWith`).
  2. **`contactTau(…, minTau)`:** if the rise at `minTau - 1e-6` already reaches the need (or that time is past the apex), the answer
     would be below `minTau`, so it is nil with one rise instead of 30. Bisection error ≤ ta/2^30 ≪ 1e-6, so nothing accepted changes.
  3. **`attackAt`:**
     - returns before building the root when the ball is above every charge's reach (contactTau's own comparisons)
     - checks the charge start vs `now + reaction` and the run-up stamina (plain numbers) before the take-off vectors
     - skips the `root - hvel * tau` that a running attack overwrote anyway
     - `BotLimits.reaction()` is now one local per charge, so the T-116 reader-site count stays 13
  4. **`scanBall`:** the attack scans inside one `BotBrain.assign` share their ball positions, keyed by the trajectory object and the
     exact grid time. A called set's path is not shared. `assign` is now a wrapper that sets and clears the memo around the old body
     (`assignTasks`).
  5. **`BotBrain.anyOpenCell`:** the Stillpoint choice (touch-3 plan + `keepCall`) asks "is some cell's margin ≥ StillpointMargin"
     instead of building and sorting the list. It stops at the first open cell, and a path's scan stops once it is below. It also
     skips a cell before building its path when some defender's standing need at the landing (+0.5 stud slack), minus the shortest
     possible flight (0.9 × flat distance / launch speed), is already below the need.
  6. **`BotTeam.pathMargin`:** defender / sample coordinates are read once. New optional `stopBelow`; without it the margin is exact.
  7. **Block lanes:** `blockLaneValue` reads the per-charge launch speed / air time / box offset / window / cut and `BlockWipeShare`
     once (`blockTops`, `blockTopWith`).
  8. **Defence read:** `predictedAttack`'s read scans share one per-step ball and root table (`ReadSteps`). A step where neither read
     can use the ball (above both hand bands) builds no root.
- **Bench** (`tools/server_bench <seed> 20`, 6v6, native, best of 3 runs per seed; another lane was running tests on the PC, so
  single runs vary ±30 %. Base = a worktree at 6770d16, run interleaved with the same load):

  | | seed 1 | seed 2 | seed 3 |
  |---|---|---|---|
  | worst frame, base → new (ms) | 42.9 → **14.3** | 42.6 → **14.6** | 39.3 → **16.1** |
  | `BotBrain.assign` p99 (ms) | 27.2 → 9.9 | 28.2 → 9.1 | 26.8 → 10.5 |
  | `BotBrain.assign` KB p99 | 1838 → 810 | 1845 → 928 | 2312 → 668 |
  | assign total ms (20 rallies) | 1050 → 452 | 965 → 438 | 1095 → 479 |

  - Mean per Set (3 seeds): Set-own 23.4 → ~5.7 ms, Set-opp 10.1 → ~5.6 ms.
  - Interpreted (`LUNE_NO_CODEGEN=1`, seed 1): worst frame 94.1 → **31.7 ms**, assign p99 66 → 15 ms.
  - The worst frames are still the Set frame (both teams' assigns, ~7–10 ms each).
  - The ≤ 16 ms target is met native (seed 3 sits at the line). Interpreted, the frame is still ~2 server frames; step 2 would be the
    next lever, and I'll ask first, as the review says.
- **Rows** (`tests/PlannerSpeed.spec`, 9; each checks a fast path against the code it replaced, kept in the spec):
  1. `attackCtx` = the per-step calls (both running values, 3 charges).
  2. `contactTau` accepts exactly what the old bisection accepted, with the same air time. This covers a need grid × 5 minTau values
     (incl. `ta ± 1e-7`) and the rise at minTau ± 1e-9 / 1e-6 / next double; ≥ 100 bisections skipped.
  3. In a 6v6 match, standing and running plans are found, and `planQuality` gives each scan pick's quality.
  4. Shared positions: `scanBall` shares only for the memo's own trajectory.
  5. `readScan` with shared steps = alone, and every shared step holds its own step's ball and root.
  6. Block tops = `blockTopAt` at every tau (before take-off, landing edge, after).
  7. `pathMargin`: exact = the old code; with `stopBelow` at exact / next doubles / ±0.3, "≥ stopBelow" holds iff the exact margin is.
  8. `anyOpenCell` = (best margin of the sorted list ≥ need), incl. need = best and the next doubles.
  9. Every `anyOpenCell` call in a 6v6 match matches the list.
- **Mutations** (each caught, reverted):
  - guard at `minTau + 1e-6` (row 2)
  - ctx with the other `running` (rows 1, 3)
  - the memo ignores the trajectory, i.e. a stale path (row 4)
  - read steps stored at k + 1, ball or root (row 5)
  - block tops at charge 0 (row 6)
  - a stopped `pathMargin` returns `stopBelow` (rows 7–9)
  - one defender's X used for all (row 7)

  Not a mutation: `<` → `<=` in the early stop is equivalent (at equality the stopped value is the exact margin).
- **`--same`:** `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/r176base` (base swept at 6770d16 from a clean
  worktree) → **IDENTICAL**, 32 sets, three times: on the first half of the changes, on the full set, and on this commit's source
  (result below). Hash unchanged.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (238 s; 886 run + 1480 cached = 2366; affected 95 of 222;
  fingerprint 23746df52338).
- **Studio:** owed (lane A), optional. T-139 step 3's server probe should show the set-frame spike gone live (`BotService.heartbeat` max on
  set frames).

### R-176 step 2 — asked first, as the review says: Q-091 (native vs the two-frame spread), with evidence; no code (Coder B)
- **Why ask:** step 1's ≤ 16 ms is the **native** number. No `src/` file has `--!native`, so the live server runs our modules in the interpreter,
  where the Set frame is still **31.7 ms**. The review says to ask before building the two-frame spread (it moves the hash).
- **Evidence (offline):**
  - `LUNE_NO_CODEGEN=1 lune run tools/sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/r176base` → **SAME CHECK: IDENTICAL**,
    8 seeds × 4 phases = 32 sets bit-identical (2 m 53 s; phase-0 hash 5a71dbb0).
  - Seed 8500 run directly in the interpreter: its log = the native base log (`diff` of the events empty, 8675 events). The interpreter
    took 17.1 s vs native 13.2 s, so it really ran without native code.
- **Proposal (Q-091):** `--!native` on the bot hot path now (hash unchanged), measured live by A's Studio server row. The two-frame spread only
  if the live Set frame stays > 16 ms.
- **Checks:** no `src/` / `tests/` change; `lune run tools/check_all` → **PASS all 6 checks** (263 s; affected 4 of 224 specs; fingerprint 5cfb6fdd64b5).
- **Next (B):** Q-091's answer → A-130 re-run once C lands T-140 / T-141.

### T-139 part 2 — DONE: one `perf` line per minute in the live recording (server step + each player's client spikes / worst frame / memory) (Coder B)
- **Why B:** lane B was waiting (R-176 on C's T-140 / T-141, Q-091 open). C is on T-140 / T-141, so B took part 2 (claim c29229f; the 12:10 / 12:25 order lines confirm it).
- **Pure core `src/shared/PerfMinute.luau`:**
  - **Server tally:** each Heartbeat `deltaTime` goes in. The line gives n / p50 / p99 / max ms, rounded to 0.01 ms. Samples are capped at
    `Recording.PerfMaxSamples`; past the cap, n and max still count.
  - **Client tally:** frames, spike frames (> `PerfSpikeMs` 50) and the worst frame. `clientStep` makes a report due after `PerfSeconds` 60 of
    summed frame dt, so the client never reads a clock.
  - **Server checks:** `validReport` (table; every field a finite number in range; frames / spikes whole numbers; spikes ≤ frames; anything else
    is dropped; extra fields are not copied). Per-player `allow` lets one report through per `PerfMinGapSeconds` 30 (a refused report doesn't move the window).
    `forget` runs on leave. `perfEvent` builds the line's fields.
- **Server (`RecorderService`):** only while a match records. The Heartbeat step goes into the tally, and a `perf` line
  (`{seconds, server = {n, p50, p99, max}, players = {[userId] = {frames, spikes, worst, mem}}}`) goes out every `PerfSeconds` of real time,
  plus a part-minute line at Stop. Begin restarts the minute. The live writer and the Studio dump store it like any other event.
  A second `OnServerEvent` listener on the **existing reliable `ReplayState` remote** takes `{ perf }`: validate → allow → keep the player's last
  report for the next line. ReplayService's `{ open }` handler ignores a perf payload (`ReplayStore.validState` → nil, row).
  NetNames documents the second payload. No new remote, no per-frame traffic.
- **Client (`PerfReportController`, new):** a PreRender handler (through `PerfProbe.wrap`, so the existing lint passes) runs `clientStep`. Once a
  minute it sends `{ perf = { frames, spikes, worst, mem = Stats:GetTotalMemoryUsageMb() } }`. It is off outside Studio when `Recording.Live` is false.
- **Config (`Recording`):** PerfSeconds 60, PerfSpikeMs 50, PerfMinGapSeconds 30, PerfMaxSamples 20000, PerfMaxFrames 60000, PerfMaxFrameMs
  600000, PerfMaxMemoryMb 65536. These are recording settings, not gameplay timings, so they are not in TuneList.
- **Headless recorder:** `tools/match_record … perf=1` (MatchRecord option `perf`; MatchSim `sim.onStep` = each rally frame's os.clock ms).
  Wall times differ run to run, so `MatchRecord.replay` compares perf lines by position only (`sameLine` / `perfBlind`). With perf off (the
  default) there is no header field and no line.
  Real run: `lune run tools/match_record .tmp/perf8500b 1 8500 set 60 1 6 0 perf=1` → 41 rallies, **8 perf lines**, e.g.
  `{"ev":"perf","frame":3314,"players":{},"seconds":60.02,"server":{"max":19.15,"n":3314,"p50":0.08,"p99":8.19},"t":60.0166…}`
  (the sim's worst frame ≈ 19–24 ms native, matching R-176 step 1). `tools/match_replay` on it → **OK, 0 mismatches**.
- **live_report (`tests/LiveReport`):** each match gets a `### Perf (T-139, n lines)` section. It has one line per minute (server step p50 / p99 /
  max, each player's `spikes/frames`, worst ms, MB), then a **match** total (worst server step; per player the total spikes / frames, worst
  frame, peak MB). The JSON carries the rows. Malformed perf lines are skipped.
- **Rows (`tests/PerfMinute.spec`, 10):** server stats + reset + non-finite; sample cap; client spike threshold (50 is not a spike, 50.01 is),
  worst, reset; **once a minute at 30 / 60 / 144 fps** (10 reports in 10 min, each gap within one frame of 60 s, every frame counted; a 3 s hitch
  = 1 spike, no double report); **validation** (round trip + 30 malformed payloads: nil / number / string / `{open}` / missing, string, NaN, inf,
  negative or boolean per field / fractional / spikes > frames / over each cap); **rate limit** (gap, per player, refusals don't move it, a flood
  of 600 in 60 s → 2, forget); line encoding; **wiring** (validate + allow before storing, only while recording, forget on leave, step from
  deltaTime, PerfSeconds timer, client wrapped / no clock / one send in the due branch); **match_record perf=1** (lines ≥ 60 s apart, every
  other line = the perf=0 log's, header field only when on, replay OK, a changed non-perf line still fails); **live_report** section + totals + JSON.
- **Mutations** (each caught by ≥ 1 row, reverted): spike `>=`; no rate limit; spikes ≤ frames check removed; the window never set;
  replay not perf-blind; client `elapsed` not reset; the server listener skips `allow`.
- **Sim hash:** `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/r176base` → **SAME CHECK: IDENTICAL** (32 sets). The
  Config hash moves e6262f2a vs 5cacf93b (new Recording keys); play doesn't.
- **Checks:** before the rebase, test_all failed only `CoordFiles.spec` on STATUS-A's R-177 heading (R-178, lane A). After rebasing onto
  A's fix 0599d0f: `lune run tools/check_all` → **PASS all 6 checks** (179 s; 408 run + 1983 cached = 2391; Config moved, so every spec was
  affected; fingerprint 250aea1de824).
- **Studio (owed, lane A, parked batch):** in a recorded Studio match (Debug.RecordMatches), after ≥ 2 min the dump has `perf` lines with the
  server step and the local player's report (`players[<userId>]`). A hitch (e.g. a 200 ms `task.wait` busy-loop in the Command Bar, client view)
  shows as spikes ≥ 1 / worst ≥ 200 in the next line.
- **Next (B):** A-136 `--!native` on the hot path + its lint row → R-175 → R-077 (12:25 order).

### A-136 — DONE: `--!native` on the server bot hot path (6 files) + a lint row that exactly that list carries it; `--same` IDENTICAL (Coder B)
- **Code:** `--!native` added to the leading directive block (line 2, right after `--!strict`) of `src/shared/BotBrain`, `BotTeam`,
  `BotDriver`, `TouchMath`, `BallSim` and `Trajectory` (the ball flight module is both: `BallSim.plan` and `Trajectory.position` are
  per-scan). Nothing else in `src/` carries it (the server's native-code budget is per place). One line per file, no other change.
- **Lint (`tests/NativeLint.spec`, 3 rows):** (1) the directive-block reader (leading comment / blank lines up to the first line of code,
  as Luau reads hot comments): found on line 1 or 2, after a header comment + blank line, with spaces / CRLF; **not** found after the first
  code line, as a trailing comment on code, inside prose (`-- --!native`), as `--!nativex`, or absent (9 cases); `--!strict` read from the same
  block. (2) the set of `src/**` files whose directive block has `--!native` = the NATIVE list exactly, each still `--!strict`.
  (3) **mutation rows:** BotBrain without the directive, and `--!native` prepended to Config, each change the scanned list.
  Before the directives were added, rows 2 and 3 failed (row 2 got an empty list), so the rows see the real files.
- **Sim hash:** `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/r176base` → **SAME CHECK: IDENTICAL** (32 sets).
  (Lune runs every module through codegen already, so offline this is a no-op by construction; the interpreter-vs-native neutrality is Q-091's
  `LUNE_NO_CODEGEN=1` evidence.)
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (231 s; 1822 run + 572 cached = 2394; fingerprint 5b27764e5783).
- **Studio (owed, lane A, parked batch, per A-136):** Bots6 server view, `BotService.heartbeat` max on Set frames (PerfProbe) with `--!native` on
  vs off (off = temporarily remove the six lines locally, not committed), plus `debug.dumpcodesize()` from the Command Bar (Server view) to show
  the six modules compiled native. ≤ 16 ms → R-176 closes; > 16 ms → (b) two-frame spread with the phase standard.
- **Next (B):** R-175 → R-077 (12:25 order).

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

### T-139 suspect 8 — DONE: the live recording's 60 s flush no longer re-scans a minute of lines (Coder B)
- **Why now:** lane B's queue still waits on C's T-140 / T-141 default; suspect 8 (A's static read, STATUS-A, item 8) was given to T-139 part 2
  at 8:19, and part 2 (B dda0554) didn't include it. Server-side, behaviour-neutral, outside the bot / physics files.
- **Cause:** every `LiveWriter.flush` ran `LiveRecording.storedBytes` (2 `gsub`s over the text) on each buffered line up to three times
  (`choose`'s cap sum, its events sum, `pack`'s per-piece size) and then once more over every finished chunk (up to 1 MB) for the index bytes,
  all in one server frame.
- **Code:** `LiveWriter.line` / `track` / `begin` store `bytes = storedBytes(text)` on the Line once, when it is added; `choose` sums
  `ln.bytes` and returns the kept texts' sizes next to them; `LiveRecording.pack(lines, limits, stored?)` takes those sizes (still computes
  them when not given) and returns each chunk's stored size as a third value. That size is exact, not an estimate: `storedBytes` is additive
  over concatenation, a line + "\n" stores `storedBytes(line) + 2`, so a chunk stores 2 + Σ `storedBytes(line)`. `m.bytes` adds it instead of
  scanning the chunk. Chunks, drops, cap / stop decisions and index bytes are the same as before, byte for byte.
- **Cost (throwaway bench, 100 track lines of ~1 KB + 100 events = R-123's 0.98 MB / 10 min rate, best of 15):** one flush **11.5 ms →
  0.21 ms**; the one-time sizing (~19 µs per line) now happens as lines arrive over the minute (3.75 ms per 200 lines in total, vs ~4×
  that before, all in the flush frame).
- **Rows:** `LiveRecording.spec` "T-139 suspect 8": the pre-change `pack` copied verbatim as the reference, 40 seeded rounds of lines drawn
  from quotes / `\` / `/` / `\n` `\r` `\t` / control bytes / DEL / UTF-8 with varied limits and oversize lines → chunks byte-identical and
  same drop count, with and without caller sizes; every returned size = `storedBytes(chunk)` (> 150 chunks); cap edge (a chunk filling the
  stored limit exactly, and 1 under it). `LiveWriter.spec` "T-139 suspect 8": a 3-minute match with a mark, uncapped and with the cap turning
  on mid-match: **0 `storedBytes` calls inside any flush**, index bytes = Σ `storedBytes` of what the fake DataStore holds, capped as
  expected. The R-123 / R-124 rows pass unchanged.
- **Mutations (all caught):** chunk size without the 2 quote bytes (2 rows fail); `choose` re-scanning (suspect 8 row); sizes not filtered
  with the texts on a capped flush (suspect 8 row); chunk bytes = raw length (2 rows); caller size off by 1 (3 rows).
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (85 s; 265 run + 2158 cached = 2423; affected 28 of 229 specs; fingerprint
  c1fb4d0776b4). No sim code touched (MatchSim doesn't load the live writer), so the sim hash is unchanged.
- **Studio:** none needed for the pure path; the T-139 part 1 Studio runs (parked batch, lane A) would show it as the absence of a 60 s
  spike. No gameplay change.

### T-139 suspect 5 (server half) — DONE: a bot at rest no longer rewrites its root CFrame every frame (Coder B)
- **Why now:** lane B's queue still waits on C's T-140 / T-141 default (R-077 items 2 / 4, R-176 re-bench). Suspect 5 in A's static read
  (STATUS-A, item 5) has a server half in B's file (`BotService`). The client half (BotLocomotion's second `render()`) is A's and not neutral,
  so I left it alone. Suspects 9 (TouchService.record) and `Stamina.tunedConfig` are server-side too, but they sit in lane C's files and C is
  mid T-140 / T-141, so I skipped them.
- **Cause:** the bot adapter's `finish` (every frame, every bot) wrote `b.root.CFrame = rootCF(b.pos, b.facing)` even when neither had changed
  since the last write. For 12 anchored rigs at rest, that wrote the same CFrame again every frame.
- **Code:** new pure `src/shared/BotRootWrite` (memo `{pos, facing}`; `take(m, pos, facing, always)` is true on the first write, on `always`,
  or when either value differs exactly, and records the pair). BotService has a single `writeRoot(b, always)`, and it is the only root CFrame
  assignment left in the file. `finish` calls `writeRoot(b, false)`. Creation, the side swap, the rally-start placement and BotDebug `place`
  call `writeRoot(..., true)`, so they write exactly as before. Each body gets `rootMemo = BotRootWrite.new()`.
- **Why it is neutral:** `rootCF` is a pure function of `(pos, facing)`. Nothing else moves a bot root: it is anchored and written only by
  BotService. TechniqueService's `anchorHitter` loops over `Players:GetPlayers()` (humans only), and the other server moves are character
  `PivotTo` calls in Practice / Role / Dummy. So after a skipped write the root still holds the identical CFrame. A NaN pair never equals
  itself, so it is written as before. Readers that sample `root.CFrame` (TouchService.record, the decisions) see the same value. The compile
  gate passes; BotService headroom is 29 (was 31: one require, one local function).
- **Rows (`tests/BotRootWrite.spec`, 3):** `take` cases (first / rest / equal values / 1e-6 move / turn-only / always / NaN). A scripted
  sequence over 3 bodies (rest, walk, turn on the spot, Y-only jump, rest, placement to the same spot and to another spot, mirrored swap,
  debug place, rest × 2): after every frame each root equals the always-write reference's CFrame, there are 0 writes in all 12 body-rest
  frames, and there are fewer writes in total. Source rows: one `CFrame = ` in BotService, inside the `BotRootWrite.take` guard; `finish`
  is the only `writeRoot(b, false)`; there are 4 always sites; every body gets a memo; TechniqueService's only root write is in the
  `Players:GetPlayers()` hold.
- **Mutations (6, all caught):** facing dropped from the compare (2 rows fail); pos dropped (2 rows); the memo never recorded (2 rows);
  `always` ignored (take row); `finish` back to an unguarded write (source row); swap site `always` false (source row).
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (72 s; 362 run + 2069 cached = 2431; affected 37 of 230 specs; fingerprint
  e0e52d2dafa8). MatchSim doesn't load BotService (it appears only in comments), so the sim hash is unchanged and `--same` has nothing to
  compare.
- **Studio:** owed (lane A, parked batch). In the T-139 Bots6 run, bots look and move the same (rally-start placement, side swap, turn on
  the spot), and the server-step p99 is compared with and without bots at rest. I can't measure offline whether the engine actually skipped
  replicating a same-value CFrame, so the gain is unmeasured until then.

### T-139 suspect 3 — DONE: the aim commit no longer scores and sorts every target cell; −25 % ms / −28 % KB native, behaviour-neutral (Coder B)
- **Why now:** lane B's queue still waits on C's T-140 / T-141 default (R-077 items 2 / 4, the R-176 re-bench). Suspect 3 in A's static read
  (the aim-commit burst, once per attack) is in B's files. R-176's fix (1) also named "stop re-allocating in `targets`", which step 1 did only for
  the Stillpoint choice (`anyOpenCell`).
- **Cause:** `BotBrain.attackAim` called `BotBrain.targets`, which builds the spike path for each of the 225 cells, scans each path's full
  `pathMargin` and sorts the list. Then it kept only the first `Config.Bot.AimTop` (12).
- **Code (BotBrain; MatchSim's A-085 recording):**
  - New `BotBrain.topTargets(contact, speedPower, side, defenders, k, t0)` returns exactly `targets(...)`'s first k entries (same
    cells, paths, flights and margins, in the same order). Once k cells are kept, `floor` is the k-th best margin so far. It only rises,
    and the final k-th margin is at least it. A cell below `floor` can't make the first k, because the order is margin first. So:
    - it is skipped before its path is built when `anyOpenCell`'s landing bound (now a shared local `landingBelow`, the same arithmetic)
      says so
    - otherwise its `pathMargin` scan uses `stopBelow = floor`; a scan that doesn't stop returns the exact margin
    - cells at exactly `floor` are kept, so ties fall to targets' cell X / Z order
  - The comparator is now `BotBrain.targetBefore`, shared by `targets` and `topTargets`.
  - `attackAim`'s pool is `topTargets(..., AimTop)`. The draw, the covered check and the fallback are unchanged.
  - MatchSim's A-085 "cells attackAim drew from" record uses `topTargets` too. `targets` stays for the A-087 forced-class search (it needs
    the whole list) and the specs.
- **Bench** (`tools/server_bench <seed> 20`, 6v6, native; base = a clean worktree at 9504251, interleaved, 2 runs per seed; other lanes
  were loading the PC):

  | `BotBrain.attackAim` | seed 1 | seed 2 | seed 3 |
  |---|---|---|---|
  | mean ms, base → new | 5.5 / 5.9 → 4.4 / 4.6 | 6.2 / 6.3 → 4.4 / 4.4 | 5.9 / 5.9 → 4.5 / 4.5 |
  | max ms, base → new | 6.7 / 6.5 → 5.3 / 5.6 | 9.1 / 9.8 → 5.4 / 4.7 | 7.1 / 6.5 → 5.6 / 5.5 |
  | KB p50 | 258 → 186 | 263 → 189 | 259 → 188 |

  - **Interpreted** (`LUNE_NO_CODEGEN=1`, 1 run per seed): mean 9.1 → 8.4 (s1) and 11.9 → 11.4 (s2), so **−5 %, within the noise**. The max
    moved both ways with the load. KB is −28 % there as well.
  - **Where the rest goes** (a `.tmp` probe, seed 1, 11 calls): 211 of 225 paths are still built (1.5 ms per call) and ~100 `pathMargin`
    scans run (2.1 ms). The landing bound rarely beats the 12th margin. So the gain comes from the early-stopped scans and from dropping the
    full list and its sort, not from skipped builds. A tighter skip would need a new proof, so I stopped here.
  - The worst server frame is still the Set replan (R-176), not this.
- **Rows** (`tests/PlannerSpeed.spec`, +3, each against `targets` itself):
  1. `topTargets(k)` = `targets[1..k]` (cell, margin, flight, every path field). The cases are 8 defender sets × 4 contacts × 2 powers ×
     k ∈ {0, 1, 2, AimTop, #list, #list + 5}. At k = AimTop it builds < 80 % of the paths `targets` builds.
  2. Ties at the k-th place, for k = 1…40 on **both sides**: no defenders (every margin `math.huge`) and a Z-mirrored scene. On side 1 the
     cells come in falling X, so a later tied cell sorts first. At least 40 k-th-place ties are seen.
  3. Every `topTargets` call in a 6v6 match (attackAim + the recording) = the first k of `targets` on the same arguments.
- **Mutations (5, all caught):**
  - `margin > floor` (ties dropped): row 2. My first tie row was side −1 only and missed it. The cells there come in sort order, so I added
    side 1.
  - `floor` = the best margin instead of the k-th: rows 1–3.
  - No truncation to k: rows 1–3.
  - Landing bound at `floor + 0.3`: rows 1–2.
  - `floor` never set (no speed-up): row 1's build count.
- **`--same`:** `sim_sweep --matches 8 --seed0 8500 --phases 4 --same .cache/sweeps/s3base-clean-9504251` gives **IDENTICAL**, 32 sets. The base
  was swept from a clean worktree at 9504251. My first base ran in this tree while I edited, so I discarded it. The sweep logs carry the
  A-085 record, so the recording path is covered too. Hash unchanged.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (211 s; 895 run + 1542 cached = 2437; affected 91 of 230; fingerprint
  782721831f21). The compile gate passes with BotBrain's 3 new top-level locals.
- **Studio:** owed (lane A, parked batch), optional. The T-139 server probe should show the attack frame's step a little lower. Nothing visible
  changes.
- **Next for B:** the T-140 / T-141 re-baseline when C lands them, then R-077 items 2 / 4 and the R-176 re-bench.

### T-139 suspect 9 — cleared by measurement: TouchService's per-frame history work is ~0.015 ms per server frame; no code change (Coder B)
- **Why now:** lane B's queue (R-077 items 2 / 4, the R-176 re-bench, A-131's re-run) still waits on C's T-140 / T-141 default. Suspect 9 is
  the last server suspect in A's static read (73e5581) that nobody had measured, and the 8:19 / 8:25 orders gave B the server side.
- **What it is:** every Heartbeat `TouchService.record` adds one Sample table (+ the root CFrame) per actor and trims the 1 s history with
  `table.remove(buffer, 1)` (a ~60-entry shift per actor). While a spike path is watched, `historyBlockers` builds a record + 5 closures per
  opposing actor.
- **Bench:** new `tools/touch_history_bench [actors] [frames]` copies that per-frame shape (TouchService needs Roblox services, so it can't be
  loaded in Lune) with `Config.Net.HistorySeconds`, and times a ring-buffer variant (the candidate fix) next to it. 12 actors, 20 000 frames:

  | per server frame | native, 3 runs | interpreted |
  |---|---|---|
  | record today (insert + shift) | 0.015 / 0.013 / 0.015 ms | 0.018 ms |
  | record with a ring buffer | 0.011 ms (×3) | 0.019 ms |
  | historyBlockers (watched frames only) | 0.0012 ms | 0.0017 ms |

  Allocations per frame: record 12 tables + 12 CFrames (≈ 5 KB); historyBlockers 7 tables + 30 closures for ~0.5 s per spike. For scale:
  one Set replan is ~14–16 ms and ~2 MB (R-176), the aim commit ~4.5 ms / 186 KB (suspect 3).
- **Decision:** no change. A ring buffer would save ≤ 0.004 ms per frame native and nothing interpreted, but it would rewrite every history
  reader in TouchService (`serverSampleAt`, `recentPositions`, `serverFlagWithin`, `coverageOf`, `historyBlockers`, the lunge / toss roots),
  which is lane C's file while C has T-140 / T-141 open. The engine calls in `record` (`FindFirstChild`, `FindFirstChildOfClass`,
  `GetState`, `FloorMaterial`, `root.CFrame`) can't be timed offline; the parked T-139 Studio run's `TouchService.record` PerfProbe line
  (A, lane A) covers them. If that line shows > 0.2 ms p99, I'll reopen this.
- **Checks:** `lune run tools/check_all` PASS (all 6 checks, 54 s; affected 12 of 231 specs, 2444 tests). Bench re-run 16:05: record 0.0138 / ring 0.0111 / historyBlockers 0.0012 ms per frame (12 actors × 20 000).
- **Studio:** owed (lane A, parked batch): read `TouchService.record` p50 / p99 / max from the T-139 server PerfProbe run.
- **Next for B:** the T-140 / T-141 re-baseline when C lands them, then R-077 items 2 / 4, the R-176 re-bench and A-131's re-run.

### Lane B still blocked on T-140 / T-141 — asked Q-095 (take over C's lapsed claim from its WIP); no code (Coder B)
- C has pushed nothing since its 8:20 AM claim; its clone still has the uncommitted T-140 / T-141 diff (last change 11:25 AM). The 90-min claim
  release applies, but the 4:15 PM order says B waits on C, so I asked instead of taking it: **Q-095** proposes B finishes T-140 / T-141 from
  C's WIP. No `src/` change; C's clone untouched.
- **Next for B:** on a yes, T-140 + T-141; otherwise the same queue once C lands them.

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

### R-176 re-bench on the T-140 / T-141 default — over the offline bar (17.5–18.0 ms native vs 16); cause = 1 / 0.7 longer flights on fixed real-time scan grids; asked Q-098, no code (Coder B)
- **Bench** (`tools/server_bench <seed> 20`, 6v6; new = 1305826 (default c53122f6), pre = a worktree at 6c7ecfa (pre-T-140); runs
  interleaved new / pre on the same load, best of 3 per seed native, best of 2 interpreted):

  | | seed 1 | seed 2 | seed 3 |
  |---|---|---|---|
  | worst frame, pre → new (ms, native) | 13.9 → **17.5** | 15.1 → **17.6** | 15.2 → **18.0** |
  | `BotBrain.assign` p99 (ms, best run) | 9.4 → 11.7 | 9.1 → 10.8 | 8.7 → 11.8 |
  | `BotBrain.assign` mean (ms) | 2.30 → 2.86 | 2.48 → 2.66 | 2.44 → 2.78 |
  | `BotBrain.assign` KB p99 | 812 → 851 | 931 → 762 | 950 → 802 |

  - Interpreted (`LUNE_NO_CODEGEN=1`, seed 1): worst frame 25.6 → 30.5 ms, assign p99 13.3 → 17.0 ms.
  - Every worst frame is still `BotDriver.replan` (the new-ball assigns); nothing new ranks.
  - Single runs vary up to +30 % (new seed 1 had one 23.2 ms run); the table uses the best of each.
- **Cause:** the scans step on fixed real-time grids (`ATTACK_STEP` 1/30 s, `READ_STEP` / `INTERCEPT_STEP` 1/60 s). Every flight is now 1 / 0.7 as
  long, so each scan visits ~1.4× the steps. The ~20 % rise per assign fits that (part of each assign doesn't scale with flight time).
- **Not changed:** a neutral speed-up has nothing left that is this size (step 1 took the memo / allocation wins). Both real levers move the hash
  (two-frame spread = R-176 step 2; scan grids in ball time = coarser bot timing). Asked **Q-098**, proposed: close on A's Studio row on the
  new default (A's dba6023 row was 7.46 ms native on the old default; ~1.4× is ~10–11 ms), step 2 only if that row is > 16 ms.
- **Owed (lane A):** the R-176 Studio row again on c53122f6: Bots6 spectate, Set-replan frame max, native on.
- **Checks:** no src / tests change (coord files only); `lune run tools/check_all` → **PASS all 6 checks** (17 s; affected 4 of 233 specs; fingerprint 9415609ce514).

### A-131 — dig split re-run on the T-140 / T-141 default (seeds 8700–8759): the rule FAILS (3 buckets), `Bot.SetByTempo` stays 0 → Q-099 (Coder B)
- **Run (A-130's rule unchanged):** `sim_sweep --matches 60 --seed0 8700 --length set --workers 14 --params .cache/tempo_off.json` / `tempo_on.json`,
  tree 7064fdd (default c53122f6), full logs, then `lune run tools/dig_split <off> <on>` (exit 1). Report hashes **0af05b15** / **c02fb0b5**;
  0 invariant failures, 0 rejected touches in both arms. Attacks 6187 / 4622, kill 45.3 / 68.8 %, side-out 71.2 / 85.5 %.
- **FAIL** (every bucket with n ≥ 200 in both arms, CI wholly below −2): 18–19 not full **−35.4 [−40.6, −30.2]**, y ≥ 19 not full
  **−44.7 [−50.2, −39.1]**, y ≥ 19 full **−10.3 [−13.7, −7.1]**.
- **Speed axis:** the spike cap is now 98 (140 × TimeScale 0.7), so the fixed 135 cut puts every attack below it. As information I re-ran the
  report with the cut at 94.5 (local edit of `DigSplit.SPEED_CUT`, restored, not committed): the same 3 buckets fail (−34.8 / −44.7 / −9.7).
  The verdict doesn't depend on the cut.
- **Cause (information):** the failures are middle × Quick (dug 14.7 % / 30.2 %) and pipe × Medium (−22.7 at ≥ 19 full); the outside at
  ≥ 19 full passes (−7.4 [−14.5, −0.3]). Flag 1 has **0 blockers up at contact in 1831 of 2850** attacks (flag 0: 38 of 4212), block-touch
  share 9.5 vs 29.6 %. Item 5: outside × slid Medium n 33 dug 45.5, unslid n 3.
- **Decision per A-131:** FAIL → flag stays 0, no flip commit, Config / TuneList unchanged. A-131's (a) names the Medium-pin trace, but that
  bucket now passes, so I asked **Q-099** (proposed: trace the missing block on Quick / Medium sets instead) before starting a trace.
- **Checks:** no src / tests change (coord files only; `tests/DigSplit.luau` back to its committed bytes); `lune run tools/check_all` → **PASS all 6 checks** (17 s; affected 4 of 233 specs; fingerprint 9415609ce514).
- **Studio:** none (offline).
- **Next for B:** A-133 re-run on the c53122f6 default (s1 re-measure + the gate), then R-077 items 2 / 4 → R-181, or the Q-096 / Q-099 answers.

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

### R-185 FIXED — A-151 rows re-stated on the T-155 ball, OldBall pins dropped (main red from d81efdb) (Coder B)
- **What happened:** my push rebased onto T-155 (8c07610, the one-ball model, default hash **2d036c6d**). I pushed before re-running the
  checks, which breaks PROTOCOL step 5. On the new ball, 4 of the 5 QuickCommit rows failed, so main went red. That is my fault.
- **The new ball changes the scene results (60 fps, seed 14800, flag 0 → flag 1):** mid0.3 M dig → dig; mid0.5 M **Block → dig**;
  mid0.7 M landed → dig; mid0.9 Q **Block → landed**; decoy0.3 M **Block → dig** (the decoy pulls the middle blocker); decoy0.7 M
  **Block → landed**. The committed box is still charged from the set and above the ball at the crossing in every mid scene, but it
  misses along the net. **On this ball, flag 1 gains no block touch in any scene and loses three.**
- **Rows now (QuickCommit.spec, 4):** flag 0 commits nobody. In mid0.3 / 0.5 / 0.7 M and mid0.9 Q the committed blocker charges ≤ 0.05 s
  after the set, is in the air at the contact, with box top ≥ ball at the crossing. Mutation → no commit. Trade-off decoy0.3: the
  committed blocker jumps before the pin's take-off and the pin's block touch is lost. Gates: a lead past the read (the `quick` scene,
  read at 0.93 s) and QuickNetDist 1 → no commit. The driver `chargeAt` mutation still fails the charge row.
- **The phase standard in d81efdb (−3.9 side-out, +2.2 dig) was measured on the old ball (be2d6d5b) and is stale.** It must be re-run
  against 2d036c6d before any flip. Flag 0 is a no-op by construction (quickCommitOn false → no call; `chargeAt` nil → the old charge
  start), so the default stays 2d036c6d. The `--same` check ran only against be2d6d5b. Q-108 is updated.
- **A's R-185 pin (a192a8a)** landed first and named the four old rows. This commit re-states them on the new ball, which is R-185's
  second half, so the OldBall pins are dropped.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (on top of a192a8a, 86 s; affected 18 of 245; fingerprint 9c50c8ad55a7).
- **Studio:** none until a flip.

### R-184 items 2–3 (part) — the quick's lost block found and fixed behind `Bot.ChargedPeak` (default 0: dig −1.3 → Q-110); ThreatRead re-stated on the one ball, its OldBall pins dropped (Coder B)
- **Item 2, cause:** no timing constant from the 0.7 ball is left in the bot files. The gap is in `bestBlockOption`'s options:
  plan (full charge, only if the blocker arrives by the plan's charge start) / uncharged peak / uncharged late. On the faster set
  the plan's charge start is about the set contact, so a blocker that arrives after it can only jump uncharged. In `quick` that
  is worth 0.071 < MinBlockValue 0.1, so nobody blocks.
- **Fix:** `BotBrain.chargedPeak(bp, from)`, the highest charge up to the plan's whose jump peaks at the crossing with its
  charge starting on arrival. It is a fourth option in `bestBlockOption` (kind "peak"), behind **`Bot.ChargedPeak`** (Config + TuneList).
  At 1, `quick` is a **Block** (box top 17.7 vs ball 13.4, read gap 1.7); ape4 changes Block → Dive (its box is higher, but
  the touch is lost).
- **Phase standard, flag 1 vs 2d036c6d** (`.cache/sweeps/r184base` = clean origin/main worktree, hashes 2d036c6d / ce399c11 /
  bfba7b8e / a2e1d141; arm `r184cp1` 35e1f538 / cee2fdbf / ef297464 / 577bae0f; 60 × set × 4, `--early-stop default`, ran to 60):
  side-out 72.4 → 72.5 (SAME), kill 44.7 → 45.4 (SAME), **dig 46.6 → 45.3 (−1.3, CI [−2.3, −0.3], DIFFERS)**, first-ball
  side-out 54.7 → 54.8, pass 0.832. **Not flipped:** default `Bot.ChargedPeak` 0, so the default hash stays **2d036c6d**
  (`--same` 8 × 4 vs r184base: **IDENTICAL**). See Q-110.
- **mid0.3 Medium can't be reached on this ball (physics, not a planner bug):** the read crossing is 14.7 studs high, 0.31 s
  after the take-off is seen. An uncharged box tops out at 13.6 (+ 0.94 ball radius), and there's no time to charge. The block on
  the read finds no option worth MinBlockValue, so the set-destination blocker's re-time stands (gap 16.1).
- **ThreatRead.spec, every scene at `Bot.ChargedPeak` 1, no OldBall pins (12 rows pass):**
  - A-147 reach row: mid0.7 M, mid0.7 Q, mid0.9 Q, quick, ape4/6/7 (gap ≤ half span + 0.5).
  - Its mutation (`_retimeOnlyForTests`): mid0.7 M / mid0.7 Q / mid0.9 Q leave no box on the crossing (was mid0.3 M).
  - New row: mid0.3 M on the one ball, `takeoffBlock` takes nobody, gap > 10.
  - pinMedium row re-stated as "peak never further": both flags peak 0.10 s after the contact. The set read's jump already
    lands within ThreatRetimeMin of the read crossing, so there is no re-time.
  - New row: the quick at flag 1 is a Block; at flag 0 there is no block task.
- **PartialBlock** `bestBlockOption` row: flag 0 (default) = the uncharged peak at peakAt. Flag 1 = `chargedPeak`'s charge (0 <
  c < plan charge), charge start ≥ arrival, apex at the crossing, and one more charge step no longer fits.
- **Item 3 (SetByTempo):** the default plays no tempo sets (`tempo_table` on r184base p0: 6296 sets, 100 % legacy, since
  SetByTempo is 0). C's T-155 SetByTempo rows (MaxSpeed 63.5: the outside reachable at Medium / High) pass. A SetByTempo 1 tempo mix
  belongs with that flag's re-run.
- **OldBall pins, still owed (fail on the new ball at the default, checked unpinned):** BlockAudit ×2, BlockGlide blockReaim,
  BotLimits guard (passes only at ChargedPeak 1), IntentDefence defenceCoverage, PartialBlock 9d, SpikeCover R-110, MatchLog ×5
  (one cached recording, kept together), EngineParity real logs (sideOut parity; passes only at ChargedPeak 1), RunAttack (C's
  item 1).
- **Not done this unit:** A-153(b), `predictContact` from the hitter's observed jump.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (581 s; 2606 tests, full; fingerprint 5a96501ad17b).
- **Rebase:** C's R-184 item 1 (e334217, new default hash **6e8d3d97**) landed while my sweeps ran. The phase standard above is
  measured against 2d036c6d, the default when the unit started. Flag 0 is a no-op by construction (the branch is skipped; no RNG,
  no state), so the default stays C's 6e8d3d97. The flag-1 numbers should be re-measured against 6e8d3d97 when Q-110 is answered.
  check_all on the rebased tree (on 44e2fbc): **PASS all 6 checks** (775 s; 2611 tests; fingerprint 82ed17e1819f).
- **Studio:** none (no default change).
- **Next (B):** Q-110 cause table → narrow ChargedPeak; A-153(b); remaining OldBall pins; A-151 re-run vs 2d036c6d.

### R-186 FIXED + A-155 steps 1-2 — ThreatRead at the live default (the quick on an owed list), `cpeak` label + per-pick log, the cause table vs 6e8d3d97 (Coder B)
- **R-186 (tests only):** `run()` no longer overrides `Bot.ChargedPeak`, so every row runs at the live default (0). Run unpinned at the
  default, only the `quick` scene fails (T-148 "every early attack…" and A-147 "a box on the read crossing"). It goes on a one-entry
  **`OWED_DEFAULT`** list in the spec ("R-184 owed: default flag"). The default rows skip it, and each has a twin ending in
  ` (Bot.ChargedPeak 1)` that keeps every scene. A guard row fails if an owed scene isn't one of the rows' scenes, **or if it starts passing
  at the default**, so the flip has to lift it. The R-184 quick row is split into the candidate row (`(Bot.ChargedPeak 1)`: Block touch)
  and **"R-184 owed: default flag: at the default nobody goes up on the middle's Quick"** (the default's documented gap, R-186 item 4).
  ThreatRead now has 16 rows, all passing. **OldBall pins, still owed:** unchanged from c32752b, and ThreatRead adds none (the owed list stays on the new ball).
- **A-155 step 1:** `bestBlockOption`'s charged option is now kind **`"cpeak"`** (PartialBlock row re-stated). Logging only: a `cpeak` option
  carries `alt` (the best other option at that spot), searchBlock adds `unc` (that bot's best non-cpeak option over every spot), and
  `fillBlockAudit` / MatchSim's `blockplan` get `cpeak = { {id, value, unc} }`, which is nil unless one went up. PartialBlock row: `alt` = flag 0's
  pick at the same spot, flag 0 has no `alt`. **Flag 0 IDENTICAL:** the 80 flag-0 logs below (20 seeds x 4 phases) are bit-identical to
  C's 6e8d3d97 baseline `a150base` (event lines, header skipped). The default hash stays **6e8d3d97**.
- **A-155 step 2, the cause table** (new `tests/CpeakTable` + spec, `tools/cpeak_table <flag0> <flag1>`). Seeds 8500-8519 x 4 phases, set
  length, crn 0. Flag 0 `.cache/sweeps/a155off`, flag 1 `a155on` (`{"Bot.ChargedPeak": 1}`). Each flag-1 cpeak pick is paired with the same set in
  the flag-0 log (same rally index / frame / team / read hitter). That only works up to each match's first divergence, so 126 of 739 picks are paired:

  | class | n | gain | touched | team dug | team won (1) | paired | that bot dug at 0 | block touch at 0 | won at 0 | won 1 − 0 (paired) |
  |---|---|---|---|---|---|---|---|---|---|---|
  | no-block → block (unc < 0.1) | 471 | 0.177 | 14.2 % | 31.8 % | 20.4 % | 79 | 32.9 % | 11.4 % | 22.8 % | −6.3 pt |
  | upgrade (unc ≥ 0.1) | 268 | 0.192 | 25.0 % | 38.1 % | 24.3 % | 47 | 12.8 % | 27.7 % | 38.3 % | −10.6 pt |
  | all | 739 | 0.183 | 18.1 % | 34.1 % | 21.8 % | 126 | 25.4 % | 17.5 % | 28.6 % | −7.9 pt |

  - **Read:** cpeak fires about 9 times per set (739 / 80), which is far more than the quick. Its boxes rarely touch (18 %) even with a planned gain of
    0.18 of the lanes. The paired rallies are worse for the blocking team in both classes (small n, so direction only). In "no-block → block", **a third of
    the picks pull a bot that dug that ball at flag 0** (into a box that touches 14 % of the time). That matches dig −1.3. "Upgrade" picks took a box
    that already touched 28 % at flag 0 and won 38 %. Arm means here (20 seeds, information only, not the standard): dig 46.3 → 45.8,
    side-out 72.4 → 71.5, first-ball side-out 54.8 → 52.5.
  - **For step 3:** the first candidate (no-block → block only) removes the upgrade class (268), but it keeps 471 picks, and a third of those cost a
    digger. My proposal is **both gates together**: cpeak only when the bot has no non-cpeak option ≥ MinBlockValue **and** the read is a quick
    (A-151's threat). That aims it at the reported scene. Next unit: count the picks under each gate on these seeds, then run the phase standard on the narrowed flag
    vs 6e8d3d97 (`--early-stop default`).
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (518 s; affected 101 of 246; 2616 tests; fingerprint 3f9cc3f46bd3).
- **Studio:** none (no default change).
- **Next (B):** A-155 steps 3-4 (narrow + phase standard) → A-153 step 2 → A-153(b) → OldBall pins.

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

### A-153(b) — the take-off read on the hitter's seen jump, behind `Bot.TakeoffJumpRead` (default 0): exact in every scene, but at 1 the phase standard loses badly (dig −6.9, side-out +6.6) → Q-116 (Coder B)
- **Cause (R-184 item 2's early read):** `BotBrain.predictContact` took the flat closest pass of the set to the hitter's hand column and
  ignored height. Probe over ThreatScenes: every scene's take-off read is within 0.008 s of the real contact except `quick`: read 0.683,
  contact 0.817 (−0.133). At the flat pass the middle's hand is still 5.9 studs under the ball. It meets the ball on the way up (gap
  +1.18 = contactTau's 1.2 band); the pin meets it at its apex with the ball +1.99 above, inside the sphere.
- **Rule (flag 1):** with the hitter's visible vertical speed, the read is the later of the flat pass and the reach time. The reach time is
  the first time, inside the column, that the ball is at most `BotBrain.APEX_REACH` above the hand on the seen jump; failing that, the
  jump's apex if the ball is inside the hit sphere there. Otherwise it stays the flat pass. `APEX_REACH` 1.2 is contactTau's band, now one
  named constant (contactTau reads it, same value). Variants tried first: 3-D closest (quick +0.033, pin +0.033), ReadBand 0.6 (pin
  +0.133), sphere radius 5 (quick −0.117). With the rule above, quick and pin are 0.000 and the rest are unchanged.
- **`BotView.vy`** (new, optional): the root's vertical speed while airborne, nil on the ground (`BotViewOf`). Bots in BotService and
  MatchSim use `BotBrain.vyAfter(air.vy0, g − air.t0)` (new wrapper on `JumpMath.vyAfter`). Humans use the root report's velocity.Y
  (`humanReadout`). Only `predictContact` reads it, and only at flag 1.
- **Live sim (seed 8500, one set):** 59 of 75 take-off reads change. The flat read was 0.02–0.26 s early on them (typically 0.1), the new
  read is within 0.06 (mostly ±0.02).
- **Phase standard, flag 1 vs 177f502c** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --against .cache/sweeps/a155ps
  --early-stop default`, out `.cache/sweeps/a153bps`; stopped at look 3, 30 sets): side-out 73.0 → 79.5 (+6.6 [4.7, 8.4]), first-ball
  side-out 55.4 → 67.7 (+12.3), dig 45.4 → 38.5 (−6.9 [−8.4, −5.5]), kill 45.7 → 50.0 (+4.2), pass 0.832 → 0.833. All DIFFERS. Flag-1
  plain hash 5b0da25f. **Not flipped:** `Bot.TakeoffJumpRead` 0 (Config + TuneList). The plain 60-seed default sweep
  (`.cache/sweeps/a153bdef0`) gives **177f502c**, so the default is unchanged.
- **One cause found (quick scene, flag 1):** the blocker's jump is the same as at 0 (take-off 0.520, box top 17.7 vs ball 13.4). The glide
  differs. The box now lands on the read crossing (read gap 1.70 → 1.04), but the read builds a straight spike and the real one is angled.
  It crosses at Z +2.72 against the read's −2.82, so the ball passes: Receive by 104 instead of Block by 103. At 0 the early read's glide
  fell short and happened to sit 4.4 studs from the real crossing. **A-155's quick touch at the default depends on the early read; the real
  limit is A-151b.** That likely explains part of kill +4.2, but not all of dig −6.9 (Q-116 proposes a cause table).
- **Rows (new `tests/TakeoffContact.spec`, 7):** flag 0 keeps the flat pass even with vy. At flag 1: a ball falling down the column is read
  where the hand comes within APEX_REACH (one step earlier it is out of reach), and no vy / the mutation `BotBrain._flatContactForTests`
  gives the flat pass. The apex case: inside the sphere → the apex step; above it → the flat pass; outside the column → nil. Every scene
  reads within 0.01 s of the real contact (≥ 10 scenes; quick and pin included). Mutation: quick ≤ −0.1 s. At flag 1 the quick meets a box
  over the ball on the read crossing, and the angled spike crosses off it (the A-151b finding, pinned). `BotViewOf` vy only in the air,
  `vyAfter` = the finite difference of `rise`, MatchSim's view passes it. JumpSetTally's live-vs-sim row builds the live view with
  BotService's vy line.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (554 s; full 248 of 248 specs, 2643 tests = 2125 run + 518 cached; fingerprint 5dfa923c5b9a).
- **Studio:** none (default unchanged).
- **Next (B):** per Q-116 (proposed: cause table flag 1 vs 0, then A-151b before any flip) → OldBall pins → the recovery report. A-156
  note from the 10:26 check-in: all 305 narrowed-cpeak sim picks came through gate (a)'s A-151 threat (STATUS-B A-155 steps 3-4: bot
  quicks don't exist in the default sim game).

### R-184 OldBall pins — every remaining spec pin re-found on the one ball at the 177f502c default and dropped; test only, hash unchanged (Coder B)
- **Survey:** I ran each pinned row with the OldBall wrapper turned off (local only, not committed). BotLimits guard and EngineParity real
  logs pass as they are (ChargedPeak 1 is the default now), so I dropped those pins. MatchLog round-trip / altered-log rows pass too. The
  rest failed. Each one was re-found or restated below, with the reason in a comment at the row:
  - **IntentDefence defenceCoverage:** the "can't reach" bot stood at a fixed (80, 60). On the one ball the top lane's receive point is
    deep at (55.5, 27.7), 40 studs away, so a dive reached it (coverage 0.22). The bot now stands 100 studs from the spot (`at + (60, 0, 80)`).
  - **PartialBlock 9d assign:** at SealMargin 2 the faster set's read spot already holds the lane (0 moved of 20 dz). This is the same
    reason the row went from 1 to 2 in T-140. Now it runs at **3**: 14 sealed, 2 read-spot fallbacks. At 4 a moved block misses the lane.
  - **SpikeCover R-110:** all six log cases are played by a committed defender. Five are played by the window dive (not_assigned at
    switch 0). 8500-1295's sharp cross is played by a plain Receive (106), and 106 also plays it at switch 0, so the window has no part in
    it. The row now asserts exactly that.
  - **BlockAudit ×2:** seed 8510 audits only 2 blocks (0 reflects). The row now uses **8519**: 11 audits, 6 wipes / 5 reflects, the most in
    8510-8525.
  - **BlockGlide blockReaim:** the far blocker glides toward the crossing (−16) after the delay. On the faster ball (crossing 0.44 s after
    the read) it then re-squares (side 0) inside the loop window. The check is now: the first steer is toward the crossing, and no steer goes away.
  - **RunAttack R-093:** a hitter at x −10 wins the gate on netX 2 / 3 (TimeScale 1, one ball) and runs. **−9.5** is the x where all six
    lose it (a scan of −13…−4 by 0.5). **A-077 item 1:** the rescue half runs on a denser grid (9 z × 7 netX × 6 hx). The old 75-set grid
    has 4 rescues, the new one has 64 of 378. The flips half is unchanged.
  - **MatchLog:** match6 seed 8505 → **8542** (tune unchanged). Seeds 8505-8541 bring no untouched ball in 12 rallies; 8542 and 8574 bring
    1 each. **R-070** seed 8534 → **8556**: bot 102's spike at frame 720, bot 3 holds its pre-dive from frame 700 and dives at 742; with the
    sticky call off the ball is dropped at 744. It is the only seed in 8500-8559 with the case (8574 / 8597 / 8613 in 8560-8619 too). The
    regression row's name and replay frame (722) are updated.
- `tests/OldBall` stays, with no spec pins (tools/block_selfnet `--old` still uses it). Its header now says so.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (760 s; affected 24 of 248 specs; 2637 tests; fingerprint 3f9dca2846ce).
- **Studio:** none (tests only).
- **Next (B):** Q-116 (waiting for the answer) → the dig / side-out recovery report vs 6e8d3d97 (the last item of R-184).

### A-161 cause table — the take-off read on 8500–8519: flag 0 vs flag 1 vs flag 1 + −0.1 s read shift (test only); wrong hitter ruled out; the shift restores the read time but not dig (it moves the place too) → Q-117 (Coder B)
- **New, test only:** `BotBrain._readShiftForTests` (0 = off). It adds seconds to the seen-jump read's time (Bot.TakeoffJumpRead 1
  with a seen vy only, never before now; the contact is the ball there). It is never in Config. `tools/match_record readshift=<s>` puts
  it in the header (`readShift`, only when set). `MatchRecord.optionsOf` brings it back for replay, and `record` restores it afterwards.
  MatchSim.Options has the new `readShift` field.
- **`tools/read_cause` + `tests/ReadCause`:** one set per seed, recorded in process. Read-only hooks on `BotDriver.takeoffBlock` and
  `BotBrain.commitDefence`, plus MatchSim `onStep` for the spike's net crossing and the block boxes at that frame. Each take-off read
  is paired with the next spike by the attacking team. `--arm <name> <flag> <shift>` / `--out` / `--table` let arms run in parallel
  processes. Numbers come from the same matches the summary counts.
- **Table** (`lune run tools/read_cause --arm ... --out`, 3 processes, ~12 min each; 177f502c values otherwise):
```
                                         | flag 0           | flag 1           | flag 1 -0.1     
sets / rallies                           | 20 / 957         | 20 / 1003        | 20 / 967        
side-out %                               | 71.7             | 79.3             | 74.7            
kill % (attacks)                         | 45.4             | 50.7             | 47.7            
dig % (attacks)                          | 45.6             | 38.4             | 38.2            
block touch % (attacks)                  | 18.6             | 18.9             | 25.5            
take-off reads                           | 2240             | 2130             | 2203            
paired with a spike                      | 2129             | 2007             | 2056            
wrong hitter (read != spiker)            | 57 (2.7 %)       | 67 (3.3 %)       | 59 (2.9 %)      
flag-0 pick differs                      | 0 (0.0 %)        | 0 (0.0 %)        | 0 (0.0 %)       
read tc - real, median s                 | -0.089           | +0.000           | -0.100          
read tc - real, mean s                   | -0.073           | -0.003           | -0.103          
|read cross - real cross| Z, median      | 4.58             | 4.57             | 3.88            
share |dZ| > half span                   | 57.0 %           | 59.9 %           | 50.2 %          
blocker in the air at the crossing       | 2062 (96.9 %)    | 1925 (95.9 %)    | 1992 (96.9 %)   
box gap at the crossing, median          | +1.60            | +1.69            | +1.20           
box top - ball, median                   | +3.34            | +4.45            | +2.94           
box covers (gap <= 0, top >= ball)       | 313 (14.7 %)     | 306 (15.2 %)     | 372 (18.1 %)    
read speed - real, median                | +7.7             | +21.0            | +4.3            
commit speed - real, median              | +7.7             | +21.0            | +4.3            
re-times / read                          | 0.45             | 0.35             | 0.59            
re-assigns / read                        | 0.00             | 0.00             | 0.01            
back to base / read                      | 0.00             | 0.00             | 0.00            
diggers pulled into the block            | 7 (0.00 / read)  | 7 (0.00 / read)  | 13 (0.01 / read)
owner digger dist to the path, median    | 12.29            | 9.29             | 14.41           
owner on the path (<= 3)                 | 80 (3.8 %)       | 67 (3.3 %)       | 101 (4.9 %)     
owner goalAt - ball there, median s      | -0.200           | -0.094           | -0.266          
owner late (> 0) share                   | 3.8 %            | 9.0 %            | 4.0 %           
read outcome: block touch %              | 18.2             | 20.2             | 23.5            
read outcome: dug %                      | 36.1             | 28.5             | 31.8            
read outcome: kill %                     | 54.7             | 60.7             | 55.9            
read outcome: error %                    | 0.0              | 0.0              | 0.0             
block touched: kill %                    | 35.4 (n 263)     | 46.0 (n 265)     | 29.8 (n 332)    
block touched: dug %                     | 14.1             | 0.4              | 17.8            
no block touch: kill %                   | 59.0 (n 1179)    | 64.4 (n 1048)    | 63.9 (n 1079)   
no block touch: dug %                    | 41.0             | 35.6             | 36.1            
no touch, owner late: dug %              | 29.0 (n 31)      | 21.2 (n 236)     | 34.3 (n 35)     
no touch, owner early: dug %             | 38.1 (n 801)     | 41.2 (n 391)     | 35.1 (n 834)    
```
- **Reading:**
  - **Wrong hitter (cause 1): no.** The flag-0 pick at the same moment never differs (0 of 2130 reads at flag 1). Read ≠ the
    spiker is 3.3 % vs 2.7 %. R-187 can't explain the loss in the sim. **Re-run on R-187 (0636dd0, after the rebase onto e0d550e): the
    whole table is byte-identical** (same read counts, every row), so R-187's case never comes up in these 20 sets.
  - **Wrong place (cause 2), block:** the read crossing is no further from the real one at flag 1 (|dZ| 4.57 vs 4.58; > half span
    59.9 vs 57.0 %). Box gap +1.69 vs +1.60, covers 15.2 vs 14.7 %. The block touches as often (18.9 vs 18.6 % of attacks). Most
    blocks miss laterally at both flags (gap > 0 on most reads), which A-151b targets.
  - **The dig loss has two parts.** (1) Off the block: block-touched spikes are dug 0.4 % at flag 1 vs 14.1 % (kill 46.0 vs
    35.4 %); the box top is higher over the ball at the crossing (+4.45 vs +3.34). (2) No touch: dug 35.6 vs 41.0 %. The owner
    digger's planned arrival is late on 236 of 627 reads vs 31 of 832 (median −0.094 vs −0.200 s): the commit's timing rides the
    exact (later) tc. The spike-speed read is +21.0 vs +7.7 studs/s over the real speed.
  - **Shift arm:** the read time goes back to flag 0's (−0.100 vs −0.089), off-block dug recovers (17.8 %), digger lateness is back
    (35 / 869). But dig is 38.2 (not within 1 point of 45.6), because no-touch dug stays 36.1 %. The shifted contact is the ball
    0.1 s earlier on the set, so the lanes are read from the wrong place: owner goal 14.4 studs from the real path vs 12.3. A-161's
    discriminator moves time and place together, so its "not within 1 → causes 1–2" doesn't follow. **Q-117** proposes a time-only
    shift plus block_out on the off-block balls before A-151b.
- **Rows (new `tests/ReadCause.spec`, 4):** shift 0 unchanged; −0.1 moves the seen-jump read by exactly −0.1 (contact = the ball
  there), never before now, and leaves flag 0 / no-vy unchanged. readShift rides the header / optionsOf and is restored after. The
  hooks only read: ReadCause.record's log is byte-identical to the plain recording at flag 0 and flag 1 (8 rallies, slow tier), with
  reads paired. crossing / closest on a straight path; a read of the wrong hitter counts as one, the right one doesn't.
- **Checks:** `lune run tools/check_all` → **PASS all 6 checks** (before the rebase: 111 s, affected 102 of 249 specs, fingerprint
  b23185034bb8; after the rebase onto R-187 / A-159 (the conflict in predictContact merged: R-187's `reached` third value + the
  shift): 838 s, cache + affected 104 of 250 specs, fingerprint f11c46066249).
- **Studio:** none (test / tool only).
- **Default:** unchanged (`Bot.TakeoffJumpRead` 0; the shift is 0 unless a test / readshift= sets it, and the code path is skipped
  at 0), hash 177f502c.

### Q-117 (a) — time-only read shift + block_out on 8500–8519: timing explains ~2.3 of the 7.2 dig points; at flag 1 blocks peak on the crossing and wipe everything Out → Q-119 (Coder B)
- **New, test only (default unchanged):** `BotBrain._readShiftTimeOnlyForTests` (false). With the A-161 read shift on, the shift moves
  only the read's times: `predictContact` returns the shifted tc but the contact at the unshifted time, plus a 4th value `placeAt`. The new
  `BotBrain.readWindow` (used by `takeoffRead` and `blockReread`) anchors the block window on the set at `placeAt` and starts each path
  `tc − placeAt` later (same flat path in space, times moved). With shift 0, placeAt = tc and readWindow = blockWindow, so the default code
  path is the old one. `match_record readshifttime=1` → header `readShiftTimeOnly` (only with a readshift), `optionsOf` brings it back,
  `record` restores it. `tools/read_cause --arm <name> 1 -0.1t` = a time-only arm.
- **Table** (`lune run tools/read_cause --table` over A-161's three arms (`.cache/a161r`, same code at shift 0) + the new arm; 177f502c values):
```
                                 | flag 0        | flag 1        | flag 1 -0.1   | flag 1 -0.1 time
sets / rallies                   | 20 / 957      | 20 / 1003     | 20 / 967      | 20 / 953
side-out %                       | 71.7          | 79.3          | 74.7          | 78.3
kill % (attacks)                 | 45.4          | 50.7          | 47.7          | 47.9
dig % (attacks)                  | 45.6          | 38.4          | 38.2          | 40.7
block touch % (attacks)          | 18.6          | 18.9          | 25.5          | 24.8
read tc - real, median s         | -0.089        | +0.000        | -0.100        | -0.100
|read cross - real cross| Z, med | 4.58          | 4.57          | 3.88          | 3.89
share |dZ| > half span           | 57.0 %        | 59.9 %        | 50.2 %        | 51.0 %
box top - ball, median           | +3.34         | +4.45         | +2.94         | +2.74
box covers                       | 14.7 %        | 15.2 %        | 18.1 %        | 20.0 %
read speed - real, median        | +7.7          | +21.0         | +4.3          | +4.3
owner digger dist to path, med   | 12.29         | 9.29          | 14.41         | 10.64
owner goalAt - ball there, med s | -0.200        | -0.094        | -0.266        | -0.264
owner late share                 | 3.8 %         | 9.0 %         | 4.0 %         | 2.0 %
block touched: kill %            | 35.4 (n 263)  | 46.0 (n 265)  | 29.8 (n 332)  | 46.7 (n 276)
block touched: dug %             | 14.1          | 0.4           | 17.8          | 12.7
no block touch: dug %            | 41.0          | 35.6          | 36.1          | 38.0
no touch, owner late: dug %      | 29.0 (n 31)   | 21.2 (n 236)  | 34.3 (n 35)   | 42.3 (n 52)
no touch, owner early: dug %     | 38.1 (n 801)  | 41.2 (n 391)  | 35.1 (n 834)  | 28.3 (n 537)
```
  (rows trimmed; the full 34-row table is the tool's `--table` output.)
- **block_out** (`match_record ... params={"Bot.TakeoffJumpRead": 0|1} blockaudit=1`, 20 sets from 8500; same rally counts as the
  table's flag 0 / 1 arms): touches 390 / 372; block-outs 32.1 → **40.3 %** of touches (Out points 13.1 → 15.0 % of rallies); played
  by the blocker's team after the touch **76 → 7**; blocker at the touch: apex (part charge) 41.8 → **62.1 %**, falling 25.1 → **8.6 %**;
  over-the-top touches Out 38.4 → **97.2 %**, wipe band 92.1 → 94.2 %; over-top / wipe on a falling blocker Out 24 % (flag 0). End
  line 81 %, median 25–28 studs past it.
- **Reading:** A-161's rule (dig within 1 point → cause 3) fails: time-only recovers 2.3 of 7.2 points (off-block dug 12.7 % and digger
  lateness are back, but the block-touched kill stays 46.7 % and early owners dig 28.3 %). The off-block loss is a block-height flaw: the
  exact read puts the box at its peak on the crossing, the top band wipes the spike, and wipes fly deep out. Flag 0's early bias left a
  quarter of the blocks falling, which met the ball lower and kept it in play. The remaining no-touch loss is place (lanes from the exact
  contact) plus owners now arriving too early. → **Q-119**: A-151b next as ordered, then a wipe-aware block height target behind a flag
  (or that first, if the Architect prefers).
- **Rows (`tests/ReadCause.spec`, +1 test, +3 checks):** time-only −0.1 moves tc by exactly −0.1, keeps `placeAt` and the contact at the
  unshifted read, the contrast (time + place) moves the contact > 0.5 stud on the same ball; `readWindow` with placeAt = tc has
  blockWindow's size, and with placeAt ≠ tc every path starts 0.1 s earlier at the same place along it. `readShiftTimeOnly` rides the
  header / optionsOf, is absent without it, and is restored after the recording.
- **Default:** unchanged (the flag and both test hooks are off; shift 0 runs the old blockWindow call). Hash 177f502c; the flag-0
  block_out recording reproduces A-161's flag-0 arm (957 rallies, same counts).
- **Process note:** the first sim launch hit the 10-min background limit and stopped mid-run. I re-ran the missing seeds and the arm, and
  re-recorded the two logs that were being written when it stopped (bo0 8514, bo1 8515).
- **Studio:** none (test / tool only).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (472 s; cache + affected 103 of 251 specs; fingerprint ab9d78b7770a),
  run after the rebase onto 93a260b.
- **Next (B):** Q-119 (A-151b by default) → T-158.

### A-164 step 1 — spike-speed read: the +21 at flag 1 was the table's units, not the read; in ball units flag 1 is exact (−0.0), flag 0 reads slow (−9.8) (Coder B)
- **Cause:** `ReadCause.stats` compared the read's speed power × `Spike.MaxSpeed` (Config units) with the spike's launch speed
  `traj.v0` (ball units: `TouchMath.buildSpikeTo` launches at `BallSim.ballSpeed(Spike.MaxSpeed)` × power, i.e. × `Ball.TimeScale`
  0.85 since T-140/T-155). At full charge that gap is exactly 140 × 0.15 = **+21.0**, flag 1's whole "error". The brain itself is
  consistent: every consumer of `speedPower` (blockWindow / readWindow / buildSpikeTo) applies `ballSpeed`.
- **Fix (test tool only):** both speed rows now compare `rd.sp × BallSim.ballSpeed(Spike.MaxSpeed)` with `traj.v0`. **No BotBrain change**:
  the read's charge `tc − takeoffAt` (first seen in the air ≥ the real take-off, where the hitter's charge starts, BotDriver `spikeFrom`) is
  already right once tc is exact. Flag 0 / default code untouched → hash **177f502c** unchanged.
- **Row (`tests/ReadCause.spec`, +4 checks):** a full-charge read of a full-charge spike reads `+0.0` (read and commit rows), a half-power
  read reads slow by half; **mutation** (the old Config-unit compare) fails with `expected +0.0, got +21.0`.
- **Re-run, 8500–8519, one set each, 177f502c** (`lune run tools/read_cause --arm "flag 0" 0 0` / `--arm "flag 1" 1 0`, `.cache/a164s1`):
  every non-speed row is identical to A-161's arms (957 / 1003 rallies, dig 45.6 / 38.4, …). Speed rows, old → ball units:
```
                               | flag 0 | flag 1
read speed - real, median      | +7.7 → −9.8 | +21.0 → −0.0
commit speed - real, median    | +7.7 → −9.8 | +21.0 → −0.0
```
  So A-162's bar (flag-1 error ≤ flag 0's) holds: |−0.0| ≤ |−9.8|. Flag 0's early read (tc −0.089 s) reads the spike ~10 studs/s slow;
  that is the default's own bias, left alone (flag 0 must stay IDENTICAL). The Q-117 (a) "−0.1 time" arm's +4.3 was in the old units too.
- **Studio:** none (test tool only).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (247 s; cache + affected 17 of 252 specs; fingerprint 3e85ab739a61).
- **Next (B):** A-164 step 2 (A-151b direction read) → step 3 `Bot.BlockWipeAware` → step 4 phase standard → T-158.

### A-164 step 2 (A-151b) — BLOCKED on Q-120: no direction cue to read in bot-vs-bot play (Coder B)
- **Baseline:** 4175807, default hash 177f502c (unchanged; no src / tests change).
- **Measured** (scratch probe over tests/ReadCause, flag 1, seeds 8500–8503, 467 paired reads): the airborne hitter's flat velocity
  is always (±24.4, 0) or 0 and its facing always (±1, 0), so neither predicts the real spike angle (−2.1 … +1.5; zero variance → no
  correlation). Contact Z vs real angle r = −0.22. |read − real crossing| > half span: 60.0 %.
- **Cause:** bot attacks always face the net (`attackTask` gets `netFacing`); the aim comes from the open-lane analysis, not facing.
  A facing / approach read is therefore IDENTICAL in the sim and can't be measured by the phase standard.
- **Q-120** proposes: `Bot.DirectionRead` (0) = the defence's own lane read (the hitter's most open cells from visible defender positions)
  + a facing term for hitters turned off the net normal (humans with shift lock). Alternative: bots turn toward their committed aim.
- **Checks:** coord-only commit (QUESTIONS + STATUS); no code changed, so `check_all` was not run.
- **Studio:** none.
- **Next (B):** A-164 step 3 (`Bot.BlockWipeAware`, independent of step 2) while Q-120 waits → step 2 per the answer → step 4 phase standard.

### A-164 step 3 — `Bot.BlockWipeAware` (0): a block timing that leaves the read crossing in the box's wipe band takes the clean charged take-off instead; flag 0 IDENTICAL (Coder B)
- **Baseline:** ac52648 (claim) on 9d2c2e4, default hash 177f502c (unchanged: the flag is 0). Q-120 (A-151b) still open, so step 3 went
  first, as STATUS said; step 2 waits for the answer.
- **Changed (BotBrain, behind the new flag only):**
  - `BotBrain.blockClean(bp, jumpAt, charge)`: the box is in the air at bp.crossAt, and the whole ball at bp.cross is below its top's
    `Spike.WipeBandHeight` band. This is blockLaneValue's own "real block" test.
  - `BotBrain.wipeAwareJump(bp, from, jMin)` tries 21 charges from 0 to 1. Each charge must start at or after `from`, and the take-off
    must be at or after `jMin`. The box peaks on the crossing when the time allows; otherwise it takes off as early as it can and rises
    through it. It keeps a candidate only if it is clean and the ball centre is not under the box bottom. It returns the one whose box
    centre is nearest the crossing height (blockPlanWindow's own aim); ties go to the lower charge; nil when none fits. A box falling
    through the crossing is never needed: a peaking box with less charge reaches the same top, takes off later and has less to charge.
  - `bestBlockOption`: under the flag, any option (plan / peak / cpeak / late) that is not clean takes the clean take-off. The charge
    starts at its arrival and after now + dt, the option keeps its kind, and the search runs once per call. If none fits, the option is
    unchanged. A lifted "peak" or "late" is a charged option outside the cpeak gate. That is on purpose: it replaces only a box that would
    wipe.
  - `retimeBlock` (the take-off read): an untouched task inside `ThreatRetimeMin` that would wipe is re-timed clean (flag 0 kept it).
    The re-timed pick and the "jump now" fallback do the same. The charge counts from chargeFrom (held) or now. If none fits, the old
    result stands.
  - Config `Bot.BlockWipeAware = 0` (tag `FLAG B made:A-164.3 decide:A-164.4 rule:A-164`) + TuneList entry.
- **Rows (new `tests/BlockWipeAware.spec`, 5):**
  - **Apex-wipe scene:** a real buildSpikeTo spike from 15.2 that crosses at 13.96, with its blockPlan (plan charge 0.63). The blocker
    arrives 0.25 s before the uncharged peak's take-off, too late for the plan's charge start.
    - Flag 0: "peak", charge 0, top 13.60 at the crossing; `TouchMath.buildBlock` at the ball's box entry gives a **wipe**.
    - Flag 1: the same kind, charge 0.55, charged from its arrival, top 16.52, clean; buildBlock **reflects** back to the hitter's court.
      The lane value is not lower (PERFECT BOTS).
  - **retimeBlock:** an uncharged task peaking on that crossing is kept at flag 0 (nil). At flag 1 it is re-timed clean, charged from
    now, and also from a held charge (take-off ≥ now).
  - **wipeAwareJump:** with plenty of time it peaks on the crossing, with the centre nearest over all 21 charges. Short of time (charge
    start ≥ crossAt − 0.55) it rises: charge 0.45, peak 0.087 s after the crossing, still clean. The take-off respects jMin. The pin's
    18.22 crossing is above any clean box (it needs a top of 20.16; a full box tops at 19.6), so it returns nil and retimeBlock keeps the
    old timing at flag 1 too.
  - **Mutation:** `BotBrain._wipeAwareOffForTests` (wipeAwareJump finds nothing). The mutation row sees the wipe come back, and the flag-1
    reflect row fails with it forced on (checked: `flag 1 charges the same option clean and the block reflects` FAIL). The row restores
    the switch afterwards.
- **ThreatScenes (all 23, TakeoffJumpRead 0 / 1 × BlockWipeAware 0 / 1):** identical outcomes except `quick`.
  - Every other blocker is late and uncharged, or its crossing is out of reach. pin / decoy cross at 18.22 with box top 18.63: a wipe
    no box can clear.
  - `quick` at TakeoffJumpRead 1: Receive → Dive (the hitter's aim moves against the lifted box, which crosses at 18.70).
    At TakeoffJumpRead 0 it stays Block by 103.
- **Hash:** flag 0 `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a164s3base` →
  **SAME CHECK: IDENTICAL** (32 sets). The base was recorded on the committed code (9d2c2e4 tree, my changes stashed); phase hashes
  059fa2e8 / 3918618e / 7207fa2b / 03ae2b98. Windows.
- **First look at flag 1, not the measurement** (match_record 4 sets from 8500, blockaudit=1, TakeoffJumpRead 1, BlockWipeAware 0 vs 1):
  wipes 40 / 88 block touches → 40 / 80; block-outs 8.1 → 8.5 % of attacks. Cause split from the blockaudit lines (ball Y at the
  touch = root Y + BoxUp + upY):
  - **30 of the 40 wipes in both arms are out of reach.** The ball meets the box above 17.66 (the highest crossing a full-charge box
    can hold clean), so no take-off fixes them. Those spikes go over the block's reach.
  - The 10 reachable wipes at flag 1 met a box whose top was 0.3–1.3 studs off the ball at the real touch. The likely cause is
    read-vs-real crossing height (the window's middle depth vs the real spike) or a late box. Not chased here.
  - So the flag can change at most a quarter of the wipes. Step 4's phase standard decides it, and the over-the-top share is a fact
    for that report (the block can't reach those spikes; that is a reach / jump question, not a timing one).
- **Studio:** none for this flag-0 slice. If it flips, A's live block rows owed (lane A).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (908 s; cache + affected full: 228 of 253 specs reached, 2525 passed + 151 cached of 2676; fingerprint f1a3828e7b03).
- **Next (B):** A-164 step 4 phase standard (TakeoffJumpRead 1 + BlockWipeAware 1 vs 177f502c, and each alone; A-151b joins if Q-120 is
  answered first) → T-158.

### A-164 step 3 tag fix — `Bot.BlockWipeAware` FLAG tag in the T-160 ledger format (Coder B)
- **Cause:** C's T-160 slice 2 (`tests/FlagLedger` / `tools/flags`) landed in the rebase right before my push of 92cb57d. Its row needs
  the tag on the line above the key (`-- FLAG <lane> made: decide: rule: state:`). I had put the tag inline in the trailing comment, so
  `FlagLedger.spec` "every switch tagged" failed: `switch without a FLAG tag: Bot.BlockWipeAware`. My pre-push `check_all` ran on the
  tree before that pull, and CI on 92cb57d will be red for this one row. This commit fixes it.
- **Fix:** `-- FLAG B made:A-164 decide:A-164 rule:A-164 state:BUILT` above the key. Comment only, so the hash is unchanged.
  `FlagLedger.spec` 7 / 7 PASS.
- **Ledger note for the Architect:** `tools/flags` now says `undecided 6 (cap 4: OVER)`. The 6 are BUILT: BlockWipeAware,
  TakeoffJumpRead, Anim.ArmReach; MEASURED: Ape, QuickCommit, SetByTempo. A-166 calls SetByTempo KILLED-kept, but its tag still says
  MEASURED; I left it alone because A-166 isn't my claim. A-164 step 4 decides two of them (TakeoffJumpRead, BlockWipeAware). I didn't kill anything to
  make room: that is the Architect's call.
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (747 s; cache + affected full; fingerprint e372ccbd00db), on the tree with T-160 slice 2.

### A-165 — `Bot.DirectionRead` 0: the block read's spike direction from visible state (option 3 + 1) (Coder B)
- **R-188 FIXED @ da60c72** (the tag fix before this entry; `FlagLedger.spec` 7 / 7, reported there under "A-164 step 3 tag fix").
- **What:** new `BotBrain.directionCells(w, team, hitter, contact, speedPower, tc)` (nil at flag 0). `BotBrain.blockWindow` /
  `readWindow` take optional `cells`: each window contact's spikes go to those cells instead of straight ahead at the
  `BlockReadDepths` depths. Wired into the three read windows: `predictedAttack` (set read), `takeoffRead` (take-off read) and
  `blockReread`'s airborne read. `quickThreat`'s planAt and `blockLanes` unchanged.
  - **Option 1 (facing):** a hitter whose flat facing is more than `Bot.DirectionFacingDeg` (5°, TuneList) off its net normal
    (and still toward the net) is read along its facing: one cell per read depth on that line, clamped to the court.
  - **Option 3 (open cells):** else the `Config.Bot.DirectionTop` (3) most open cells of a spike from the read's contact, as
    `BotBrain.topTargets` scores them on the defending team's own visible positions (`BotBrain.defenders`, its reaction) — the
    same scorer the hitter's `attackAim` draws from, but never its softmax draw, aim commit, plan or rng.
  - Config: `Bot.DirectionRead` 0 with `-- FLAG B made:A-165 decide:A-164 rule:A-164 state:BUILT`; `tools/flags` now
    says undecided 7 (cap 4: OVER) — A-164 step 4 decides three of them (TakeoffJumpRead, BlockWipeAware, DirectionRead).
- **Rows (`tests/DirectionRead.spec`, 6 / 6):** flag 0 = straight window; option 3 (defence crowded on +Z → the 3 cells are
  topTargets' cells, all on -Z, window crossing moves > 0.5 studs to the open side from a contact 3 studs off the net); option 1
  (facing 15° → cells on the facing line per depth, crossing follows the body against the open side; facing 2.5° → the open-cell
  read); **visible state only** (two different hidden `w.prev` attack tasks with aim / contactAt / commit + a different `w.rng` →
  the same cells, window size and crossing to 1e-12; `VisibleStateGuard.check()` = nil at flag 1); the ThreatScenes quick's read
  crossing within the half span of the real one (A-153(b)'s "touch owed to A-151b": was 5.54 off, now 1.26); mutation
  `BotBrain._directionStraightForTests` → the straight crossing, the option-3 shift gone.
- **ThreatScenes, TakeoffJumpRead 1, DirectionRead 0 → 1** (scratch probe, |read − real crossing Z|): quick 5.54 → 1.26,
  mid0.7Medium 2.71 → 0.51, mid0.9Quick 2.65 → 0.40, mid0.7Quick 3.85 → 1.74, pin / decoys 1.84 → 1.22; mid0.3Medium 1.76 →
  4.22 and mid0.5Medium 6.81 → 7.20 worse; apes unchanged (3.1). **The loop is visible already:** in pin / decoys the hitter's
  real crossing moves too (−25.41 → −26.56) and the ball lands instead of a block touch; in quick the real crossing flips sides.
- **read_cause on 8500–8519** (one set each, 177f502c tree + this change; `tools/read_cause` now takes a per-arm Tune list,
  `--arm "flag 1 + dir" 1 0 Bot.DirectionRead=1`; "flag" = Bot.TakeoffJumpRead, "+ dir" = Bot.DirectionRead 1):

  | | flag 0 | flag 0 + dir | flag 1 | flag 1 + dir |
  |---|---|---|---|---|
  | share \|dZ\| > half span | 57.0 % | **51.3 %** | 59.9 % | **52.9 %** |
  | \|read − real cross\| Z median | 4.58 | 4.01 | 4.57 | 4.23 |
  | box gap at the crossing, median | +1.60 | +0.38 | +1.69 | +0.96 |
  | box covers | 14.7 % | 16.9 % | 15.2 % | 19.8 % |
  | block touch % (attacks) | 18.6 | 23.8 | 18.9 | 26.6 |
  | block touched: kill % | 35.4 | 58.0 | 46.0 | 66.5 |
  | kill % (attacks) | 45.4 | **51.1** | 50.7 | **63.1** |
  | dig % (attacks) | 45.6 | **42.7** | 38.4 | **29.4** |
  | side-out % | 71.7 | 71.9 | 79.3 | 83.8 |

  - The read is better on every place number (6–7 points fewer reads off by > half span, box gap down 1.2 / 0.7, more covers and
    block touches), **but kill swings hard up and dig down** — the A-165 "watch for a loop" case. Block touches now turn into
    kills far more often (35 → 58 %, 46 → 67 %): the boxes meet the ball on the open lanes, and the touches go off the hands
    (wipe / tool), not back. My first guess: the box now sits where the hitter's open lanes cross, so it meets the ball at its
    edge and top band instead of square, and the straight-ahead lane it used to stuff is left open. **Not decided here.** Per
    A-165, the hitter's lane distribution before / after (and a block-touch wipe / reflect split by box-edge distance) is owed
    with step 4; a lane mix collapsing onto one cell would be a bug. Flag stays 0.
- **Hash:** flag 0 `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a164s3base` →
  **SAME CHECK: IDENTICAL** (32 sets; Config hash changed, play didn't). Default stays **177f502c**.
- **Studio:** none at flag 0. If it flips, A's live block rows owed (lane A).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (653 s; cache + affected full: 2576 passed + 143 cached of 2719; fingerprint 01690103485a), after `git pull --rebase` (R-188 process note). Warnings: default hash unmeasured for this tree (O2: covered by the `--same` IDENTICAL above, flag 0); flags 8 undecided > 4 (A2) — this adds one BUILT flag that A-165 ordered; step 4 decides three.
- **Next (B):** A-164 step 4: one phase standard with TakeoffJumpRead / BlockWipeAware / DirectionRead, each alone and combined,
  vs 177f502c, with the hitter's lane distribution and the block-touch outcome split for DirectionRead (the loop check above).

### A-164 step 4 — phase standard: TakeoffJumpRead, BlockWipeAware, DirectionRead alone and combined; none pays, all three stay 0 → Q-123; lane mix: no collapse (Coder B)
- **Baseline:** `.cache/sweeps/a155ps` (177f502c, 60 × set × 4). Every arm: `sim_sweep --matches 60 --seed0 8500 --length set --phases 4
  --params <arm>.json --against .cache/sweeps/a155ps --early-stop default --out .cache/sweeps/a164s4<arm>` on the d39cf6f tree (flag-0
  play = 177f502c; C's later T-171.1 delete is hash-identical). Margins as declared by `default`: side-out ±1.5, kill ±2, dig ±2.

  | arm (flags = 1) | stop | side-out | first-ball SO | dig | kill | verdict |
  |---|---|---|---|---|---|---|
  | all three | look 2 (20) | **+11.7** [9.9, 13.5] | +21.4 | **−16.1** [−17.8, −14.5] | **+17.6** [15.8, 19.5] | all DIFFERS |
  | TakeoffJumpRead | look 3 (30) | **+6.6** [4.7, 8.4] | +12.3 | **−6.9** [−8.4, −5.5] | **+4.2** [2.7, 5.7] | all DIFFERS |
  | DirectionRead | look 5 (50) | −1.9 [−3.3, −0.6] | +0.0 | **−2.5** [−3.7, −1.4] | **+4.8** [3.7, 5.8] | all DIFFERS |
  | BlockWipeAware | look 6 (60) | +0.4 [−0.7, 1.4] | +0.3 | −0.4 [−1.1, 0.4] | +0.7 [−0.1, 1.5] | kill, dig SAME; side-out no verdict |
  | DirectionRead + BlockWipeAware | look 6 (60) | +0.1 [−1.1, 1.3] | +3.6 | **−4.9** [−5.9, −4.0] | **+6.6** [5.6, 7.5] | kill, dig DIFFERS |

  (plain 95 % CIs of the stopped prefix; the RCIs are in each `report.txt`.) TakeoffJumpRead alone reproduces A-153(b)'s 30-set numbers
  to the decimal: R-187's reach-band change didn't move it. Phase hashes: all c06c7dfe…, TakeoffJumpRead (as A-153(b)), DirectionRead
  be9d5d42…, BlockWipeAware badf7f9d…; N4 warns on the attack denominators (−21 % / −11 %): more kills = fewer attacks per rally.
- **A-161 flip rule** (flip only if kill or side-out pays or is neutral and no metric's CI is below 0): TakeoffJumpRead, DirectionRead, the
  pair and the combination all fail (dig's CI below 0). BlockWipeAware alone is neutral (no CI excludes 0, kill leans +0.7). It is
  flip-eligible on the letter of the rule but doesn't pay (A-164: "flip only what pays"), and with DirectionRead it makes things worse
  (dig −2.5 → −4.9). **Nothing flipped: all three stay 0, default 177f502c.** Proposal for their ledger state in **Q-123**.
- **Lane mix (A-165 "watch for a loop", the 5:10 PM note; new `tools/lane_mix` + `tests/LaneMix`):** every non-serve Spike's free path
  (contact + v0, no block) gives the hitter's lane: angle off straight, direction (outward / across), the landing cell (3 depths × 3 widths
  from the defence's side). The collapse check is the largest cell's share and the normalised entropy of the 10 cells. The tool's kill % matches each
  report's (45.3 / 63.5 / …). Seeds 8500–8519 × 4 phases, all six arms:

  | arm | attacks | kill % | max cell | entropy | block touch % | off-block kill % | wipes (kill %) |
  |---|---|---|---|---|---|---|---|
  | 177f502c | 8525 | 45.8 | 0.351 | 0.801 | 19.0 | 34.9 | 870 (64.9) |
  | TakeoffJumpRead | 7787 | 49.9 | **0.449** | **0.765** | 19.6 | 40.1 | 662 (92.1) |
  | DirectionRead | 7692 | 49.7 | 0.290 | 0.887 | 23.7 | **55.3** | **1304 (77.4)** |
  | BlockWipeAware | 8581 | 45.1 | 0.354 | 0.802 | 19.0 | 34.2 | 875 (63.7) |
  | Dir + Wipe | 7599 | 50.9 | 0.295 | 0.886 | 25.0 | 56.7 | 1311 (82.0) |
  | all three | 6717 | 63.5 | 0.314 | 0.872 | 25.9 | 63.2 | 1246 (88.1) |

  - **DirectionRead: no collapse, the lanes spread out** (entropy 0.80 → 0.89). Hitters leave short-centre (23.7 → 14.0 % of attacks;
    block touches there 20 → 49 %) for the mid / deep cells (29.5 → 43.7 %). **The extra kills come off the block:** wipes +50 %, and a wipe
    kills 77 % of the time (was 65 %). Off-block kills are 26 % of all kills (was 14.5 %). Clean kills by cell barely move.
  - **TakeoffJumpRead is the one that narrows the mix:** short-L (the short sharp cross, as the defence sees it) 35.1 → 44.9 % of attacks,
    and its kills are *clean*: short-L kill 24 → 47 %, dug 68 → 44 %. That is a digger problem, not a block one.
  - **All three:** both effects stack (short-L kill 60 %, off-block 63 %). That is why it is far worse than the two singles added up.
- **Where DirectionRead's extra kills land (`tools/block_out`, blockaudit logs, 20 sets from 8500; flag 0 = Q-117's `bo0`, same tree play):**
  first block touches 18.6 → 23.8 % of attacks, **block-outs 5.9 → 13.4 % of attacks** (32 → 56 % of touches). **Over-the-top touches
  (radius only) 29 → 46 % of touches, and 38 → 87 % of them go out.** Past-the-edge touches don't grow (30 → 24 %), so the window's place
  and the box edge aren't the cause. **Height is the cause:** the box reaches the open lane's crossing on a part charge (rising 7 → 25 %,
  falling 25 → 33 %), under the ball. The combination is the same (over the top 46 %, 93 % out; block-outs 16.4 % of attacks).
- **The blend arm (5:10 PM, "if the window should blend"):** not run. The data says the window's place is right (|dZ| > half span
  57 → 51 %, edge touches down, no lane collapse). The box height is wrong, and blending the window back toward straight would only meet
  fewer of those balls. A blend arm would also need a new knob while A-169's no-new-flag rule holds. Offered as option (c) in Q-123.
- **Option 1 (facing) in bot-vs-bot (A-169 ask; scratch probe wrapping `BotBrain.directionCells`, 8500–8519, DirectionRead 1):** it fires
  on 0.9 % of calls (166 / 18417 at TakeoffJumpRead 0, 138 / 15497 at 1), on bodies turning between tasks. It drove **1 of 1923 take-off
  reads** (|dZ| 1.55) at TakeoffJumpRead 0 and **0 of 1621** at 1. Option 3 drove the rest (|dZ| > half span 51.3 % / 52.2 %). So nearly
  every effect above is option 3.
- **Digger owners (A-164: "note it after step 4"; `tools/read_cause`, 8500–8519):** owner goalAt − ball median: flag 0 −0.200 s,
  TakeoffJumpRead 1 −0.266 (Q-117), DirectionRead −0.158, all three −0.090. So timing gets *better* in the combination. **Place gets worse:**
  the owner's distance to the real spike path is 12.3 (flag 0) → 17.3 studs (all three), and no-touch dug falls 41.0 → 26.8 %. The flag-1
  dig loss is the owners' place on the short sharp cross (the lane table above), not their timing. Per A-164, no re-timing was done.
- **Code (tools / tests only, hash unchanged):** `tests/LaneMix.luau` (lane bins, rows paired with MatchRecord.attackOutcome + wipe from
  the block's launch, collapse share / entropy, the report), `tools/lane_mix.luau` (`name=dir` arms, `--seeds a-b` to pair a stopped arm
  with a full one; decodes only touch / point / rally lines). `tests/LaneMix.spec` (4 tests): straight / sharp across / outward / out bins
  on built spikes that land on their aim; the width third mirrored by court side (the same aim on both courts = the same cell; a
  mutation dropping the mirror fails it); rows skip serves and rejected touches and pair kill / off-block wipe kill / dug; collapse
  1 cell = (1, 0), even = (1/10, 1).
- **Process:** the claim (d39cf6f) ran past 90 min with no note. The 45-min refresh was a one-line claim commit, and the T-113 commit guard
  refused it because the new tool was already in the tree ("code changed since the last full check"). I didn't work around the guard,
  and I didn't run check_all alongside the sweeps (rule 6b). Next time I'll keep tool code out of the tree until the sweeps are done, so the
  45-min note can go in.
- **Studio:** none (no default change).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (148 s; cache + affected 24 of 263 specs, 2743 tests; fingerprint
  e8b736382622; default hash 177f502c → 177f502c), on db7fccf (after T-171.1). The first run failed stylua on the new files; they are formatted now. Mirror
  mutation run by hand: the mirror test FAILs, the others pass. WARN flags 6 undecided > 4 (Q-123 proposes deciding 3).
- **Next (B):** waits on Q-123 for the next consumer fix. Meanwhile T-171.2–.5 (standby deletes; C did .1).

### T-171.2 — DONE: `Bot.IntentKeep` deleted (kept board, frozen set read, intent tick, `IntentTickHz`); refactor, `--same` IDENTICAL, 177f502c (Coder B)
- **What went (A-168, Q-122 row "IntentKeep"; A1 structure-only):** the flag-1 path was the kept board, read only on `Bot.IntentBoard` 1
  (itself KILLED, A-159). Deleted: BotBrain `memoOf`, `frozenRead`, the local `takeoffRead` (the kept-board take-off read; the public
  `BotBrain.takeoffRead` of T-148 stays), `keepsBoard`, `BotBrain.intentTick`; `intentDefence`'s `keep` / `attackId` params (every caller
  passed nil: a fresh board, attack id 1); BotDriver `IntentAdapter` / `IntentState` / `newIntentState` / `intentTick`; BotService's and
  MatchSim's intent adapter, tick call and state; ServerBench's two `intentTick` targets; Config `IntentKeep` (+ its FLAG tag) and
  `IntentTickHz`; TuneList `Bot.IntentKeep`. The tick returned before building a world whenever `IntentKeep` was 0, so removing the call
  changes nothing.
- **What stays:** R-144's base-task memo. `IntentMemo` is now `{ key, base }` (the set key and the planner's tasks at the last plan point),
  `baseMemo(w, team)` builds it; readSpots / commitDefence read the defenders now on a fresh board, as at `IntentKeep` 0. `memo.cover` was
  written but only the tick read it: gone. `BotBrain.newIntent` and the `World.intent` / Plan / Commit state plumbing stay (R-144 uses them).
- **Rows:** `tests/IntentTick.spec` → `tests/IntentMemo.spec` (5 tests): the keep-1 / tick / driver-tick rows went with the code. Kept:
  R-144 at the take-off commit (now also asserts the re-stamp `goalAt = now + 3`, plus a no-memo teeth row), the take-off commit = the
  plain slice 2b call with a live read (teeth: the set-time read differs) and the memo holding exactly `key` + `base`, a later plan point
  = the plain call (new teeth instead of the keep-1 arm: the drifted world gives other tasks than the set's plan point), board 0 keeps no
  memo, no World.intent = slice 2b. `ShadowKeep` wiring row: arms board 0 / 1 (the keep-1 arm is gone). `IntentDefence`: 4 calls drop the
  `nil, nil`. **Mutation (seen, restored):** commitDefence's `baseMemo` → nil → the R-144 row FAILs, the rest pass.
- **Tool:** `tools/intent_table` still reads `Bot.IntentKeep` from a log header (old logs carry it); comment says so.
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a164s3base` → **SAME CHECK: IDENTICAL**
  (32 sets; Config hash 7e57927c vs 1ee3f4d7: Config changed, play didn't). `default_hash --record` = **177f502c unchanged** (inputs
  03a7861f5cd3).
- **Ledger:** `tools/flags` lists no IntentKeep: KILLED-not-deleted 11 (was 12), BUILT 6. Handbook 07 still names IntentKeep in two rows
  (Architect's file).
- **Studio:** none (no live behaviour change).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (587 s; cache + affected full: 2609 passed + 126 cached of 2735;
  fingerprint f0eefba6f548). WARN flags 6 undecided > 4 (unchanged; Q-123).
- **Next (B):** T-171.3 ReadShadowKeep, unless Q-123's answer lands first.

### A-171 retag — DONE: TakeoffJumpRead / BlockWipeAware / DirectionRead → KILLED (kept); comment only, hash 177f502c (Coder B)
- **What (A-171, Q-123 proposed ledger):** the three FLAG tags in Config go `state:BUILT` → `state:KILLED`, `decide:A-171 rule:A-171`
  (A-171 holds the stopping rule for the one remaining run). Each gets a one-line revisit pointer: TakeoffJumpRead → Q-123 consumer 2
  (digger cover of the short sharp cross at flag 1); DirectionRead and BlockWipeAware → consumer 1 (block height on the open lane,
  A-171 (a)). Their TUNE comments now carry the A-164 step 4 numbers instead of "decided by step 4". No value moved.
- **Order note:** A-171 asked for this before T-171.2; T-171.2 (b329540) was already in, so it lands right after it. Nothing depends on
  the order (different lines).
- **Rows:** `FlagLedger.spec` real-Config row pins all three at KILLED with decide A-171.
- **Ledger:** `tools/flags` → 34 tagged, **undecided 3 (cap 4)**: the 6 > 4 WARN is gone (left: A's ArmReach, RunCycle, RunSmear).
- **Hash:** `default_hash --record` → **177f502c** unchanged (inputs 4f9852f3e210; only Config's manifest line moved).
- **Studio:** none.
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (578 s; affected full: 2591 passed + 144 cached of 2735; fingerprint
  122f163b1a68).
- **Next (B):** A-171 (a): extend the block check to "ball above box top − WipeBandHeight, over the top included", measure
  DirectionRead + the extended check vs 177f502c (one phase-standard run, A-171 stopping rule). T-171.3–.5 stay standby between runs.

### A-171 (a) — DONE: the block check tops the read window's highest crossing (Bot.BlockWipeAware); DirectionRead + extended check vs 177f502c doesn't pay (dig −2.5) → the block-read line parks, all three flags stay KILLED; hash 177f502c (Coder B)
- **Code (behind `Bot.BlockWipeAware`, still 0 / KILLED):**
  - `BlockPlan` gains `hi` / `hiAt`: `blockPlanWindow` keeps the window's highest net crossing inside the box's Z span
    (`blockHalfSpan` around the middle crossing), never below the middle one; one spike → `hi = cross`.
  - `blockClean` also needs the whole ball under the wipe band at `hi` / `hiAt` (a lane over the top or in the band fails).
    `wipeAwareJump` takes only boxes that are clean on both and also tries, for each charge, the take-off that peaks on `hiAt` (full
    charge included).
  - **No-block fall-back (A-171 "no new mechanic"):** `bestBlockOption` drops an option with no clean timing. If none is left, it
    returns nil, as for any unreachable block. `retimeBlock` returns a third value `true` when nothing tops the read.
    `BotDriver.takeoffBlock` then sends that blocker to a base task where it stands (A-147's drop path; commitDefence gives it a
    defence task). A body already charging keeps its block.
- **Rows:** new `tests/BlockTopHi.spec` (3 tests):
  - A two-lane window (contact 15.2: deep lane crosses 13.96, short lane 12.55) carries `hi` = the deep crossing at its time. A one-spike
    plan has `hi = cross`. A lane outside the span is not `hi`.
  - A box charged between "clean on the middle" and "clean on the high lane" is not clean (the middle-only check calls it clean). The
    deep lane meets it in the band or over the top. `retimeBlock` at flag 1 re-times to more charge, and `buildBlock` reflects both lanes
    back with no wipe. Flag 0 keeps the task and never drops.
  - A start where only the middle crossing can be held: flag 1 → no option and `retimeBlock` drops. Flag 0 and the mutation keep a block.
  - **Mutation `BotBrain._topHiOffForTests`** (middle crossing only, the A-164 step 3 check), run by hand: rows 2 and 3 FAIL, row 1
    passes; restored.
  - `BlockWipeAware.spec`: the step-3 mutation row now expects no option. With `wipeAwareJump` off there is no clean timing, so A-171 (a)
    drops the option. The 18.2 pin row expects `retimeBlock`'s drop value `true`, where the old timing used to stand.
  - Not covered by a row: the `takeoffBlock` drop branch itself. `retimeBlock`'s value is pinned; the driver branch runs in the measured
    sweep only.
- **Flag 0:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a164s3base` → **SAME CHECK: IDENTICAL**
  (32 sets). `default_hash --record` → **177f502c** unchanged (inputs 985ce8d367f5).
- **Phase standard (A-171, one run):** `sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --params {"Bot.DirectionRead":1,
  "Bot.BlockWipeAware":1} --against .cache/sweeps/a155ps --early-stop default --out .cache/sweeps/a171adirwipe`, run on 5a34009 + this tree.
  **STOPPED at look 5 (50 sets):**

  | metric | 177f502c → arm | diff | 95 % CI (50 seeds) | early-stop verdict | old Dir + Wipe (A-164 step 4) |
  |---|---|---|---|---|---|
  | side-out | 72.6 → 70.2 | **−2.4** | [−3.8, −0.9] | DIFFERS (look 5) | +0.1 |
  | first-ball SO | 54.7 → 55.3 | +0.7 | [−0.8, 2.1] | (info) | +3.6 |
  | dig | 45.7 → 43.2 | **−2.5** | [−3.6, −1.4] | DIFFERS (look 4) | −4.9 |
  | kill | 45.1 → 49.8 | **+4.8** | [3.8, 5.8] | DIFFERS (look 3) | +6.6 |

  N4: attacks −11.2 % (more kills, fewer attacks per rally), rallies −1.7 %.
- **A-171 stopping rule** (pays = side-out CI ≤ 0 **and** dig CI ≥ 0): side-out passes, **dig fails** → **doesn't pay**. Nothing flipped.
  `DirectionRead`, `BlockWipeAware` and `TakeoffJumpRead` stay KILLED (kept), and the block-read line parks. The BlockWipeAware Config
  comment now carries this result; the FLAG tag is unchanged.
- **Why it didn't work (`tools/block_out`, blockaudit logs, 20 sets from 8500):**

  | arm | block touch % of attacks | block-outs % of attacks | over the top % of touches (→ out) | wipe band % (→ out) |
  |---|---|---|---|---|
  | flag 0 (`bo0`) | 18.6 | 5.9 | 28.7 (38 %) | 22.8 (92 %) |
  | DirectionRead (step 4) | 23.8 | 13.4 | 46.0 (87 %) | 28.7 (57 %) |
  | DirectionRead + extended check | 23.8 | **15.6** | **46.0 (93 %)** | 26.8 (84 %) |

  The extended check didn't reduce the over-the-top touches at all. So the balls that go over the box are not the read window's lanes
  that the check can see. Most likely they are real spikes that cross higher than any window lane. **Not verified**: that would need a
  per-touch "real crossing vs `bp.hi`" column, which I didn't build because the rule says park. Side-out improved anyway (−2.4 vs +0.1),
  probably because blocks that can't top the window are dropped and those blockers defend instead. That is not enough to pay for the
  digs lost.
- **Studio:** none (no default change).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (535 s, then 157 s after `default_hash --record` (fingerprint 7f5f58327326); cache + affected full: 2590 passed + 152 cached of 2742;
  fingerprint 3221f4b769e4). Its O2 WARN (hash unmeasured) is answered by the `--same` IDENTICAL and the `default_hash --record` above.
- **Next (B), per A-171's stopping rule:** bot hitters turning toward their aim (A-165 option 2), then T-158. T-171.3–.5 stay standby.

### R-192 — FIXED as "intended" (Q-130): the swap is the touch-3 plan's earliest-contact rule and it pays; `Bot.PlannedHitter` built + measured (side-out −9.9) → stays 0; hash 177f502c (Coder B)
- **Cause table (R-192 item 1), new `tests/SwapCause` + `tools/swap_cause`:** in process, read-only hooks on `BotBrain.assign` (the
  touch-3 plan on our own Set) and `BotBrain.planAttackChoice` (every candidate's attack plan): the set plan's hitter vs the bot the plan
  gave the attack task vs who spiked; the planned hitter's state (candidate / air / busy), `tc` gap and distances. 8500–8519, one set each:

  | option | n | swap % | later (planned had a plan, another met the set first) | air / busy / no reach | after (re-plan) |
  |---|---|---|---|---|---|
  | outside | 495 | 5.9 | 4.4 | 0 / 0 / 0 | 1.4 |
  | opposite | 163 | 31.9 | 28.8 | 0 / 0 / 0 | 3.1 |
  | middle | 1039 | **77.9** | **77.3** | 0 / 0 / 0 | 0.6 |
  | pipe | 253 | 19.0 | 18.2 | 0 / 0 / 0 | 0.8 |
  | all (incl. 150 no-option) | 2100 | 44.7 | 43.7 | 0 | 1.0 |

  Middle "later" swaps: 801 of 803 taken by an **outside** running in, median `tc` 0.03 s earlier, 17.3 studs from the contact (the
  middle: 8.1). The re-assign path is `assignTasks` touch 3: the earliest contact among the candidates wins, and nothing carried the set
  plan's hitter. The planned hitter was never airborne, busy or out of reach.
- **Fix tried (item 2), behind new `Bot.PlannedHitter` 0** (FLAG tag, TuneList row): the bot setter's task carries `setFor` (the set
  plan's hitter, flag 1 only); at touch 3 `BotBrain.setForOf(w.prev, mine)` reads it, and `BotBrain.pickAttacker` gives the attack to
  that hitter whenever it has a plan, else the earliest contact. Flag 0 = the old loop, same order and ties.
  - Swap with flag 1 (item 3): 44.7 → **1.2 %** (middle 77.9 → 0.8 %; no "later" swaps left; the rest are re-plans after the pick).
- **Phase standard** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --params {"Bot.PlannedHitter":1} --against
  .cache/sweeps/a155ps --early-stop default --out .cache/sweeps/r192ph`). **Rule declared before the run: flip unless kill or side-out CI
  is below 0.**

  | metric | 177f502c → flag 1 | diff | 95 % CI (60 seeds) | early stop |
  |---|---|---|---|---|
  | side-out | 72.3 → 62.5 | **−9.9** | [−11.1, −8.7] | DIFFERS at look 2 |
  | first-ball side-out | 54.7 → 45.0 | −9.7 | [−11.0, −8.4] | (info) |
  | kill | 44.9 → 40.6 | **−4.3** | [−5.3, −3.4] | DIFFERS at look 2 |
  | dig | 45.9 → 44.4 | −1.5 | [−2.4, −0.5] | DIFFERS at look 6 |

  N4: attacks +6.9 % (WARN): rallies get longer because there are fewer kills. **Doesn't pay → stays 0**, tagged `state:KILLED`
  (decide / rule R-192, kept; revisit with Q-130 item 2).
- **Why (`tools/attack_calib .cache/sweeps/r192ph` vs C's a156base table):** middle/b3/good kill **52.1 → 36.9 %**, block touch **18.0 →
  36.6 %** (n 11 224 → 10 987). When the planned middle hits, the 3 blockers charged for it do stop it. The outside crossing in beats
  them. So the swap is a better-placed hitter taking over, which is R-192's "intended" branch. Documented on `BotBrain.pickAttacker` and
  the Config line. With the planned hitter hitting, kill *does* fall with blockers charged within the middle option (54.2 / 42.7 / 36.9 %
  for b1 / b2 / b3): T-158's flat `BlockKeep` is the swap's doing. **Q-130** proposes the follow-up: the set plan predicts the touch-3
  attacker and values / charges blockers for it.
- **Rows:** `tests/PlannedHitter.spec` (4 rows):
  - `pickAttacker`: planned wins at a later `tc`, else the earliest, ties go to the first; mutation `_pickEarliestForTests`.
  - `setForOf`: setter's task only, teammates only, flag 0 gives nil.
  - In play (seed 8500, 24 rallies): flag 1 same 51 of 51, 0 not-chosen; flag 0 later 18; the mutation at flag 1 brings back later 18.
  - SwapCause's hooks only read: its log equals the plain recording, line for line.
- **Flag 0:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a164s3base` → **SAME CHECK: IDENTICAL**
  (32 sets). Default hash **177f502c** unchanged.
- **Ledger:** after the rebase onto fc199aa, C's `Bot.AttackCal` (BUILT) plus this flag made 5 undecided. With this flag KILLED by its
  pre-declared rule, it's 4 (cap 4). Q-130 item 1 asks the Architect to confirm or overrule.
- **Studio:** none (default unchanged).
- **Checks:** on 00567d1 + this change: `default_hash --record` → **177f502c** (inputs 36d966d0a06d); `check_all` → PASS: all 6 checks
  (695 s, fingerprint 567402918670). **After the rebase onto fc199aa** (A's T-172 / T-169.1 / R-191 and C's T-158 step 2 came in), re-run:
  `default_hash --record` → **177f502c** (inputs 01b5097ff74b); `check_all` → **PASS: all 6 checks** (572 s; 2635 passed + 144
  cached = 2779; fingerprint 514ac125dada); flags 36 tagged (BUILT 4, KILLED 15). Rebased twice more (C's SeamAudit spec; C's d94368a tools selene pass, which
  also rewrote `tools/default_hash.txt`): `default_hash --record` → **177f502c** (inputs 582728cdfbe1); `check_all` → **PASS: all 6
  checks** (137 s; 217 passed + 2563 cached = 2780; fingerprint 3b0088501938); `tools/swap_cause` is selene-clean.
- **Next (B):** Q-130 item 2 (the set plan predicts the attacker) if the Architect takes it; else the T-171.3–.6 standby deletes.

### T-171.3 — DONE: `Bot.ReadShadowKeep` deleted (A-124 (b) read keep); refactor, `--same` IDENTICAL, 177f502c (Coder B)
- **Pick:** the CURRENT ORDER puts A-165 option 2 (bot hitters turn toward their aim) before the standby deletes, but it moves the hash, so
  it needs its own flag and phase standard. The ledger is at the cap (undecided 4: C's `Bot.AttackCal`, A's `ArmReach` / `RunCycle` /
  `RunSmear`), and handbook 07 says a fifth needs one decided first. Q-130 (set plan predicts the attacker) is also unanswered. So this is the standby
  delete. A-165 option 2 starts once a slot frees up, or once the Architect says it may go over the cap.
- **Baseline:** base 2e3da808, default hash 177f502c, predicted: no change (the flag-1 path was only reachable with `Bot.ReadShadowKeep` 1
  on top of `Bot.IntentBoard` 1, both KILLED).
- **What went (A-168, Q-122 row "ReadShadowKeep"; A1 structure-only):** `BotBrain.readShadowKeep` (nil at flag 0) and its two call sites'
  6th argument; `BotTeam.laneOdds`' `shadowKeep` parameter, the keep / re-weight / renormalise branch and `LaneOdd.shadowed` (only set
  with a keep); Config `ReadShadowKeep` + its FLAG tag; TuneList `Bot.ReadShadowKeep`. `laneOdds` is again T-090's read: blocked cells
  dropped, softmax over the rest. `auditReadCells`' shadow bit uses `pathBlocked` on its own and stays.
- **Rows:** `tests/ShadowKeep.spec` deleted. All 3 of its rows tested the keep path (keep k re-weighting, A-102's seal scene at keep > 0,
  the flag wiring). `tests/SeamAudit.spec`: the board-2 arm (board 1 + ReadShadowKeep 1) is gone; boards 0 / 1 now assert
  "a shadowed cell has no mass" unconditionally. The drop rule stays covered by TeamDefence's laneOdds row ("block dropped") and
  SeamAudit's boards 0 / 1 on the real take-off read. **Mutation (seen, restored):** laneOdds keeps blocked cells (`if true`) → SeamAudit
  board 0 + board 1 "cells are the read" FAIL, TeamDefence laneOdds row FAILs.
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a164s3base` → **SAME CHECK: IDENTICAL**
  (32 sets; Config hash d3087c7d vs 1ee3f4d7: Config changed, play didn't). `default_hash --record` → **177f502c** (inputs 47902e7b8bd5).
- **Ledger:** `tools/flags` → 35 tagged, undecided 4 (cap 4). Handbook 07 still lists ReadShadowKeep in two rows (Architect's file).
- **Studio:** none (no live behaviour change).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (413 s; cache + affected full: 2630 passed + 144 cached of 2774;
  fingerprint 9440645fcf5e).
- **Next (B):** A-165 option 2 once the ledger has a free slot or the Architect says it may go over the cap; Q-130 item 2 if it's
  picked; otherwise T-171.4 ReadMatch.

### A-178 item 2 — MEASURED: `Bot.SetPredictsHitter` (the set plan predicts the touch-3 attacker), neutral, stays 0, Q-131 (Coder B)
- **Baseline:** base 6d760f37, default hash 177f502c, predicted: flag 0 no change. Rule declared before the run (A-178, as Q-130 put
  it): flip unless the side-out or kill CI lies entirely below 0, else KILLED (kept).
- **What (behind new `Bot.SetPredictsHitter` 0, FLAG tag + TuneList row):** `BotBrain.predictAttacker(w, mine, setterId, setTraj, side,
  at, hitter, approach)` is `pickAttacker`'s earliest contact over the `planAttackChoice` plans (canonical grid, planned from the set
  contact `at`) of our free, grounded teammates other than the setter. Each one is first moved at cruise speed toward where it will be:
  the option's hitter to its approach, the others to their transition spot (`phaseSpot`). Own-team plan only. In `chooseSet` (flag 1),
  every option's planned set path (`setArrival` now also returns the legacy path; tempo options use `calledSet`) gets a prediction.
  Blockers are counted at the predicted bot's contact and time. No attacker = not ready; another bot = ready. The `setplan` log carries
  `predicted` (nil at flag 0); `tests/SwapCause` rows carry it too.
- **Rows** (`tests/SetPredictsHitter.spec`, 1 fast + 1 slow):
  - scene: an outside running in (10 studs back, tc 1.00) beats the middle standing under its set (tc 1.13), so it is predicted
    (= the earliest `planAttackChoice` tc). The setter, busy and airborne bots are never predicted (nil).
    Mutation `_predictPlannedForTests` (only the option's hitter) → the middle.
  - in play (seed 8500, 24 rallies): flag 1 predicted = spiker **29 / 38** vs planned = spiker 20 / 38, every plan named; flag 0
    names none. Mutation → 20 / 20 (no edge), which fails the row's "prediction beats the plan" check. The first try (bots planned
    from their pass-time spots) got only 24 / 44; projecting to the set contact fixed it. Misses are near-ties (0.03–0.07 s).
- **Flag 0:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a164s3base` → **SAME CHECK: IDENTICAL**
  (32 sets), run on the final code.
- **Phase standard** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --params .cache/a178on.json --against
  .cache/sweeps/a155ps --early-stop default --out .cache/sweeps/a178ps`): stopped at look 5 (50 × set × 4), everything SAME within margin.

  | metric | 177f502c → flag 1 | diff | 95 % CI (50 seeds) |
  |---|---|---|---|
  | side-out | 72.6 → 72.4 | −0.1 | [−0.8, 0.6] |
  | first-ball side-out | 54.7 → 54.4 | −0.3 | [−1.1, 0.5] |
  | kill | 45.1 → 45.2 | +0.1 | [−0.5, 0.7] |
  | dig | 45.7 → 45.8 | +0.1 | [−0.5, 0.6] |

  N4: denominators within 0.6 %. **Neutral**: the swap hitter meets the same set ~0.03 s earlier near the same point, so the blockers
  charged barely change. By my declared reading the rule passes. But A-178's text ("side-out CI ≤ 0 and kill CI ≥ 0") is ambiguous, and
  a flip moves the hash and adds per-option attack planning to every set choice for no gain. So it stays 0, tagged
  **`state:MEASURED` decide:Q-131**, and **Q-131** asks the Architect to decide (proposed: KILLED (kept), revisit with T-158's refit).
- **Ledger:** `tools/flags` → 36 tagged, undecided **5 (cap 4: OVER)**: this flag, MEASURED, waiting on Q-131.
- **Studio:** none (default unchanged).

### T-171.4 — DONE: `Bot.ReadMatch` deleted (T-090 part 9b min-max spot match); refactor, `--same` IDENTICAL, 177f502c (Coder B)
- **Pick:** CURRENT ORDER (1:07 AM Dec 4) B line: A-178 item 2 (done, Q-131 open) → **T-171.4**. A-165 option 2 still waits for undecided ≤ 3.
- **Baseline:** base b40ea2b1, default hash 177f502c, predicted: no change (the match / unreached / "open" paths ran only with
  `Bot.ReadMatch` 1; at 0 `readDefence` got no options, so `left` = ∞, every spot was reachable and the greedy order ran).
- **What went (A-168, Q-122 row "ReadMatch"; A1 structure-only):** `BotBrain`'s read-options block (match / now / arrive closure and its
  `byId` map) → `BotTeam.readDefence(visible, members)`; `BotTeam.matchMinMax`, `BotTeam.ReadOptions`, `readDefence`'s `opts` parameter,
  its unreached-spot drop and the role-"open" lane-cell loop (only reachable with `opts.now`). The greedy fill is the old `o.match = nil`
  branch written straight (same strict `<` over members in id order, same flat distance / speed arrival). Config `ReadMatch` + its FLAG
  tag; TuneList `Bot.ReadMatch`. `tests/BotParams` drops the key from its discrete-switch list / comment.
- **Rows:** `tests/ReadMatch.spec` deleted (7 of its 8 rows tested matchMinMax / the reach rule / the perf budget = the flag-1 path, incl.
  the spec's perf row the task names). Its flag-0 row (the greedy order on the 2-blocker pin set, both pins) moved to
  `tests/TeamDefence.spec` as "readDefence: greedy spot order on the pin set". **Mutation (seen, restored):** drop `not used[col]` (a
  member takes two spots) → 3 TeamDefence readDefence rows FAIL, the moved row included.
- **Knock-on:** `tests/TestCache.spec`'s lint row "every budgetOk spec registers nocache" asserted ≥ 3 budget specs; ReadMatch was one,
  so it now asserts ≥ 2 (MatchLog, VisibleStateGuard) with a comment. First `check_all` caught it (1 fail, nothing else).
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a164s3base` → **SAME CHECK: IDENTICAL**
  (32 sets; Config hash 12ac8610 vs 1ee3f4d7: Config changed, play didn't). `default_hash --record` → **177f502c** (inputs b8ab040303c0).
- **Ledger:** `tools/flags` → 35 tagged, ReadMatch gone; undecided still 5 (cap 4: OVER: AttackCal, SetPredictsHitter (Q-131), ArmReach,
  RunCycle, RunSmear). Handbook 07 still lists ReadMatch in two rows (Architect's file).
- **Studio:** none (no live behaviour change).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (144 s; cache + affected full; fingerprint f5ba6f02755d).
- **Next (B):** T-171.5 SealLine (keep the `blockplan` read fields if anything logs them), then T-171.6 ServeIntent.

### T-171.5 — DONE: `Bot.SealLine` deleted (T-090 part 9d line seal); refactor, `--same` IDENTICAL, 177f502c (Coder B)
- **Pick:** CURRENT ORDER (1:07 AM Dec 4) B line: T-171.4 (done, cb55ccb5) → **T-171.5**. No OPEN blocker / major R for B.
- **Baseline:** base 80f45eb5, default hash 177f502c, predicted: no change (`sealSpot` returned the spot unchanged at `SealLine` 0, so
  `sealed == bp.spot`, `unsealed` stayed nil and the fall-back never ran; `readDefence`'s `sealed` needed `SealLine == 1`).
- **What went (A-168, Q-122 row "SealLine"; A1 structure-only):** `BotBrain.lineLane` + `BotBrain.sealSpot` (only callers: assign and the
  flag-1 rows); in `assign` the sealed / `unsealed` spots and the fall-back loop → `spots = blockSpots(bp.spot, six)`, one `goUp` per spot;
  `BotTeam.readDefence`'s sealed branch (the line spot always at `Read.LineDepth`). Config `SealLine` (+ FLAG tag), `SealMargin`,
  `SealLate`, `Read.ShortCrossDepth`; TuneList `Bot.SealLine` / `SealMargin` / `SealLate`. **Kept:** `Bot.SealPinZ` (tools/line_cross and
  tools/line_defence use it as the pin-contact test; comment says so) and the `blockplan` audit read fields (readContact / readTc /
  readKind / readHitter / readSpot; block_trace, read_error, read_kind log them) — untouched.
- **Rows:** PartialBlock "9d lineLane / sealSpot" and "9d assign: the sealed box holds the line lane" deleted (flag-1 only). "9d
  readDefence" rewritten to the flag-0 behaviour: a pin attack's line spot stays at LineDepth whether our block covers the contact's line or
  not (both pins), the spot is on the pin's side, and a middle contact keeps it. Header comment updated. **Mutation (seen, restored):** the
  line spot at `R.CrossDepth` → the row FAILS.
- **Knock-on:** `tests/BotTune.spec` used `Bot.SealMargin` (range −3..3) as the fake drill's second tuner param (BotParams takes ranges
  from TuneList). Swapped to `Bot.GlideKeep` (range −2..3, non-discrete) with the fake's thresholds moved inside the range: "rejects a
  touch" below −1.5 (was −2), bad value −2 (was −3), search start −1.8 (was −2.4); optimum 1.5 / trick > 2.5 / outside 9 unchanged. 31 / 31
  pass. `tools/tune/pilot.json` dropped `Bot.SealMargin` from its params (it tuned a dead knob at flag 0).
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a164s3base` → **SAME CHECK: IDENTICAL**
  (32 sets; Config hash 3a88e549 vs 1ee3f4d7: Config changed, play didn't). `default_hash --record` → **177f502c** (inputs 7ed805ad8e5d).
- **Ledger:** `tools/flags` → 34 tagged, SealLine gone; undecided 5 (cap 4: OVER: AttackCal, SetPredictsHitter (Q-131), ArmReach,
  RunCycle, RunSmear — unchanged). Handbook 07 still lists SealLine in two rows (Architect's file).
- **Studio:** none (no live behaviour change).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (541 s; affected full: 2627 passed + 144 cached = 2771; fingerprint
  5ed2d8af2f28). Expected WARN: 5 undecided flags > 4 (unchanged).
- **Next (B):** T-171.6 ServeIntent delete, then bot hitters turn toward their aim once undecided ≤ 3 (A-179).

### A-180 retag — DONE: `Bot.SetPredictsHitter` → KILLED (kept); comment only, 177f502c (Coder B)
- **Why separate:** the 2:07 AM review (c885f3bf) asked for this retag inside the T-171.5 commit, but it arrived in the rebase right
  before T-171.5's push (584c023d), so it gets its own small commit.
- **What:** the Config FLAG tag `made:A-178 decide:A-180 rule:A-178 state:KILLED` (was `decide:Q-131 … state:MEASURED`) + a one-line
  A-180 comment; no value moved. `FlagLedger.spec` pins state KILLED and decide A-180 (fails on the old tag).
- **Ledger:** `tools/flags` → 34 tagged, **undecided 4 (cap 4)**; the A2 WARN is gone. That meets A-179's "undecided ≤ 3" only after one more
  decision, so bot hitters turning toward their aim still waits.
- **Hash:** `default_hash --record` → **177f502c** (inputs 297572fd4a42; only the Config comment changed).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (539 s; 2627 passed + 144 cached = 2771; fingerprint 197e165443cb).

### T-171.6 — DONE: `Bot.ServeIntent` deleted (T-102 serve with intent); refactor, `--same` IDENTICAL, 177f502c (Coder B)
- **Pick:** CURRENT ORDER (2:07 AM Dec 4) B line: T-171.5 (done, 584c023d) + A-180 retag (623258ae) → **T-171.6** (A-173). No OPEN
  blocker / major R for B (R-063 / R-069 wait on T-098 / T-100 per their own status lines).
- **Baseline:** base d1b0c8f9, default hash 177f502c, predicted: no change. At `ServeIntent` 0 `BotServe.uses` was false for every part,
  so `serveTask` drew `chance(r, 0.5)` first and ran T-083's seam serve (same draws), the jitter draw never ran, and both jump-serve aim
  sites fell through to the old path. The live / sim serve memory had no rng and fed only the intent view.
- **What went (A-173):** in `shared/BotServe` the whole intent half: `Receiver` / `View` / `Parts` / `Choice` / `Body` types,
  `receiversOf`, `receiversFrom`, `view`, the scoring (`parts`, gains, line risk), `uses`, `pJump`, the softmax `pick`, the floater
  grid + its cache, `choose`, `jumpAim`, `withError`, `yawError`. `BotBrain.serveTask`'s three intent branches, the jitter arm and its
  7th `intent` argument. BotService: `state.serveMem` / `serveTrack` (init, swap flush, match reset), the intent view at the serve, the
  `onTouch` feed and `spikeAimFor`'s jump-serve intent branch (`aim_serve_intent` counter); the autopilot's trailing `nil` argument.
  MatchSim: `serveMem` / `serveTrack`, the swap flush, the `onTouch` feed, `serveView`, `jumpServeAim` (+ `serveIntentJump` counter).
  `SideSwap.memory`. Config `ServeIntent` (+ FLAG tag), `ServeIntentParts`, `SeamTime`, `SeamTie`, `ServeSeamGain`, `ServeWeakGain`,
  `ServeHitterGain`, `ServeDeepGain`, `ServeErrorCost`, `ServeAimError`, `ServeAimErrorMin` (+ its `HumanLimitValues` entry), `ServeTemperature`,
  `ServeRepeatPenalty`, `ServeShallowGap`, `ServeJumpMin`, `ServeTop`; the 15 TuneList keys. `BotLimits.NAMES` is 4 names now
  (`ServeAimErrorMin` was read only by `withError`).
- **Kept:** the serve → pass tracker (`newMemory` / `notePass` / `passOf` / `noteServe` / `recentOf` / `passQuality` / `newTrack` /
  `onTouch` / `flush` / `zone`) and Config `ServePassScale` / `ServeMemory`. tests/MatchMetrics, SimSweep's pass-quality table and
  tests/ServeSplit (tools/serve_split) replay logs through them. `tools/serve_split` reads plain logs, not intent, so it stays.
- **Rows:** BotServe.spec 17 → 4: the pinned pre-T-102 serve row stays (no intent arg / override now). **Mutation (seen, restored):**
  `chance(r, 0.6)` → the row FAILS. Memory row (the `view` lines dropped), zones, the tracker row stay. Deleted: every flag-1 row (choose,
  seams, weakest passer, hitter, line risk, style, mixing, receiversFrom, `uses` bits, part-3 arms, the two MatchSim intent runs).
  BotLimits.spec: the serve aim-error row and its reader-count entry gone, OLD / PERFECT drop the key. MatchFormat.spec's swap row
  and SideSwap.spec's first row lose their serve-memory checks; the rest of each row is unchanged. OneBall.spec's allow-list loses BotServe (no grid).
  ShardTimes: the 5 deleted slow rows' keys removed.
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a164s3base` → **SAME CHECK: IDENTICAL**
  (32 sets; Config hash 787c8950 vs 1ee3f4d7: Config changed, play didn't). `default_hash --record` → **177f502c** (inputs e6648a2d8de9; after the rebase onto C's T-158 commit a23f9438, which changed Config and
  the hash record, re-recorded → **177f502c**, inputs b9c582dd3be0).
- **Ledger:** `tools/flags` → 33 tagged, ServeIntent gone; **undecided 3 (cap 4)** after the rebase (C's a23f9438 retagged AttackCal KILLED). Handbook 07 still lists ServeIntent in its
  "delete queued" row and the A-078 note (Architect's file). That ends T-171 (.0–.6).
- **Studio:** none (no live behaviour change at flag 0).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (468 s; affected full: 2631 passed + 126 cached = 2757; fingerprint
  b712bf0f4715). After the rebase onto 234d3252: **PASS: all 6 checks** again (635 s; 2613 passed + 144 cached = 2757;
  fingerprint fd7384952eeb).
- **Next (B):** undecided is now 3, which meets A-179's "≤ 3". So next is bot hitters turning toward their aim (A-179), unless the Architect re-orders.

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
