# Code reviews

> Owner: **Architect**. Coder: fix OPEN items (blocker → major → minor) and report `R-### FIXED @ <sha>` in `coord/coder/STATUS.md`.

> **ARCHIVE (2:45 PM PST Nov 30, T-123 speed-up):** CLOSED / fixed-in-code reviews moved **verbatim** to `coord/architect/archive/REVIEWS-closed.md`.
> Only open items stay here. Grep the archive for an ID a task or answer cites; don't read it whole.
> **Owed Studio rows from archived reviews (lane A, batched Play Solo; updated 7:10 AM PST Dec 1):** **R-172 step 2**'s stats row once B lands it
> (0 untrusted / implausible / fallbacks per sprint dive at lag 0 and 0.1), **R-168**'s foot-fault row at lag 0 / 0.1 (floater + jump serve from
> inside; no `rejected foot_fault` cancel line), **T-138**'s Bots6 rally (BotService loads, 0 errors — 2 minutes), R-174's capture once fixed,
> R-038's dig row (claimed by A d83ed87), **R-202**'s T-133 late-grace row at `IncomingReplicationLag` 0.1 and 0.2 (C 397d999; archived 6:17 PM Dec 5), R-199's optional lag-0.3 serve-toss look, T-122's 1080p / small-window captures (MCP can't resize; offline layout rows cover sizes), and the
> **2-client rows** (T-128 dive / run through a second player and the net; T-132 fade only on the moved player's screen + the R-163 bumped human;
> R-038; R-173 remote re-dive; T-122 another account is not owner) — MCP runs Play Solo only, so the 2-client rows go to the human or a
> Clients-and-Servers session. **Passed and struck:** (A, 3f4cef4) T-129 21-stud dive + net row at 60 / 30 fps (worst bounce 0.137);
> (A, 6a6eae5) R-038 map-slice timing (0 of 11 over 33 ms); (A, 19e79a9) R-171 one thump + reject within RTT; (A, c63684f) T-122 owner rows;
> (A, d01ae54) R-173 chained dives; (A, 1257665) R-169; (A, 7048e5d) R-165 step 3; (A, 4b14de2) R-146; (A, c4465d4) T-096 part 3 step 3;
> (A, 4942ced) R-170; (A, a61fb37) R-154; (A, 6129e55) R-165 step 4; (A, e04a9a6) R-140, R-032, T-133 late-grace row; (A, 3f25b35) R-167;
> earlier R-164 capture, R-156, R-159, T-132 slice 2 Play Solo rows, T-117 part 2, R-153 / R-157, R-143, R-035, R-122, R-060.
> Live confirmation still owed by the first live recording: R-117 / R-125 / R-131 (no twitching bot).

### R-215 — minor (review of T-213 part C @ 7688cc1b, 5:05 AM PST Dec 6 scheduled run; class "drawn ball inside the body" (the cap case) + the task's item 5 not built; Coder C, pure, before T-213 part A wires the behind / side cases) — the overhead FK grid skips the balls behind the root that `BackBehind` exists for (where `ClearMax` can bind and draw the ball inside `HeadClear`), and the side reach has no trunk tilt
- **Where:** `src/shared/HighReceive.luau` `backShift` (the last line `return math.min(s, p.ClearMax)`), `bodyShift`; `tests/HighReceive.spec.luau` row 5 (`for _, f in { 0, 0.5, 1.0, 1.5 }`, x −1 … 1) and row 4's last case ("inside the head: capped at ClearMax": ball 0.5 behind the head centre, s = 1.5, so the drawn ball centre ends **1.0** from the head centre).
- **Problem:**
  1. **Behind the root.** `backShift` has a whole branch for f < 0 (`BackBehind` 1.4 at f −1) and the report's own table (`overhead-high/report.md` (c)) has the f −0.5 (h +2.29, step 1.0) and f −1.0 (h +2.58, step 1.4) entries, both reached with the hands apart. None of those cells is in the FK grid. With your `HeadClear` 1.85 (not the report's 1.55) the clearance step there is larger than the report's, and wherever it passes `ClearMax` 1.5 the cap returns a shift that leaves the ball **inside** `HeadClear`, silently. Ball radius 0.94 (`Ball.Diameter` 1.875) + the head's half-size ≈ 0.57–0.6 (RigFK `Head`) ≈ 1.5: row 4's capped case (1.0 from the head centre) draws the ball about 0.5 into the head. The task's item 4 is "never drawn inside the head".
  2. **To the side.** The task's item 5 (from `OVERHEAD_HIGH.md` "To the side: trunk tilt + hips to 2.5 studs; T-208's shuffle beyond") and the report's (c) numbers: no lean x ≤ 1.0; **trunk tilt 20° toward the ball** x ≤ 1.5; tilt 20° + hips 0.75 x ≤ 2.0–2.5. You built the hips (`SideMax` 0.75, good) but no tilt, and the grid stops at |x| 1.0, so the x 1.0–2.5 band (the one the human's "Body goes to ball" pick cares about) is untested.
- **Fix (exact):**
  1. `backShift` returns **two** values: `s` (capped at `ClearMax`, as now) and `rest = max(0, sNeeded − ClearMax)`, where `sNeeded` is today's uncapped `s`. `bodyShift` returns `rest` as a second value too. Part A hands `rest` to T-208's footwork (`ReceiveContact.footwork` travel, added to the travel it already computes); say so in the module header. No new Config key.
  2. New `HighReceive.sideTilt(x, p)`: Waist roll toward the ball, `0` while |x| ≤ `TiltFrom`, then linear to `TiltMax` 20° at |x| = `TiltFull`; new Config keys `Anim.HighReceive.TiltMax` 20, `TiltFrom` 1.0, `TiltFull` 1.5 (report (c)), in TuneList "Animation", read through `Tune.get`. `bodyShift` stays a position; the tilt is a separate value the wiring puts on the Waist (the R-211 rule: tilt through the trunk, both shoulder pivots move together). The FK row applies it on the key before the hand solve.
- **Rows (`tests/HighReceive.spec.luau`):**
  - row 4: replace the "capped at ClearMax" case: the same ball gives `s` = 1.5 and `rest` = sNeeded − 1.5 > 0, and `(ball − (head + (0, 0, s + rest))).Magnitude ≥ HeadClear − 1e-6`.
  - row 5 (FK): add **f −0.5 and −1.0** (pass heights 1.8 / 2.29 / 2.58, the report's) and **x ±1.5, ±2.0, ±2.5** at f 1.0 (pass h 1.43, dig h 1.0). Each cell: with `s + rest` applied (rest as a whole-body move, the footwork stand-in), the ball ≥ `HeadClear` − 0.01 from the head centre; hands ≤ 0.15 from their targets for x ≤ 2.0 (report: reached); at x 2.5 print the miss (report: 2.0–2.5 is the edge) and require only the guards; elbows 15–130 where the hands reach; `PoseGuard.check` clean; feet down with the CoM inside the soles (≥ −0.05). Put the per-cell `s`, `rest`, tilt and miss in STATUS.
  - **Mutants:** `rest` always 0 (row 4 + the f −1 cells fail); tilt off (the x 1.5 / 2.0 cells miss > 0.15); `TiltFrom` 0 (the x ≤ 1.0 cells change: a row that the centre column carries no tilt).
- **Hash:** client pose only, `default_hash` measured (expected 5afd20dc unchanged).

### R-205 — minor (T-202 part 1 review, 12:10 PM PST Dec 5 live check-in; the design's own numbers; Coder A, in T-202 part 2) — the reach budget is one horizontal scalar, so it drops the arms' share and the fore / aft poses the research table split by axis; 51 % of a uniform grid isn't the coverage that matters
- **Status:** OPEN, **Coder A**, in T-202 part 2 (before the Studio pair). Part 1 itself is accepted as IN CODE.
- **What:** `ReceiveContact.budget(d)` takes the flat distance from the sweet spot and fills lunge 2.5 → hips 1.0 → lean 0.41 → slide 0.4 → cheat 0.5 = 4.81, in any direction. The research table (`receive-contact/animation_techniques.md` §4, "Numbers for our hitbox") budgets **per axis**:
  - sideways: lunge 2.5, hips 1.0, lean 0.6, **shoulders / arms 0.3** (the dropped inside shoulder moves the platform), cheat 0.5 → ≈ 4.9, plus the 0.4 slide for the last of the ≈ 5.3 half-width;
  - fore / aft: **step-in / sit-back pose 1.0**, hips 0.8, lean 0.4, arms 0.5, cheat 0.3 → ≈ 3.0;
  - up / down: low / high variants 1.0, knee + hip drop 0.8, lean 0.3, platform pitch 0.5, cheat 0.3 → ≈ 2.9.
  With one scalar, a ball 2.5 ahead takes a 2.5 "lunge" share pointing forward, but the 3 × 3 zones are height × side only, so no authored pose delivers a forward lunge (`side` = lunge.X / LungeReach → the centre zone). And the arms' sideways share is missing.
- **Fix (part 2):**
  1. Budget per axis in the root's frame (side / fore-aft / vertical), with the arms' share on each axis; realise fore / aft with a step-in / sit-back offset on the centre-column keys (or say why the zone keys already cover it).
  2. **Coverage that matters:** report zero-miss coverage **per box face** (front / sides / top / bottom / back) and **on real contact points** (every receive / dig contact relative to the receiver's root, from a Bots6 recording or a `match_record` log). The uniform 729-point grid counts the back face and the far corners, where balls almost never arrive. Give the max and the 95th-percentile miss on real contacts.
  3. If real contacts still miss at zero-miss coverage < 90 %, stop and put the options in QUESTIONS for the human (longer lunge 3.0, slide 0.6, cheat 0.75, or Option B as a measured flag), with the numbers each buys. Don't raise the caps on your own: the human picked "lean to make up the distance".
- **Confirmed:** your reading of "clamped so the ball stays on our side" is the intended one (the platform never sits past the ball; the normal never points back at the body). Not the net plane.
- **Architect's own correction:** `RECEIVE_CONTACT.md` §4.1 said option A "reaches the whole shell except the far corners". That came from the per-axis table, not a measured coverage. A's 51 % is the first measurement; §4.1 now says so.

### R-193 — minor (spot-check CharacterController, class D exit paths: character reset / death; Coder C, player's own mechanics) — a reset mid-dive leaves the lunge's LinearVelocity driving the dead root
- **Status:** **REOPENED, part 2 (11:55 PM PST Dec 4, A-181).** Part 1, the client lunge stop at 97526b7, passes A's Studio row. Part 2, **Coder C**: the server-side stop on `Humanoid.Died`, because the server copy keeps lunge speed after the ownership hand-off (A 7b80781, Q-132).
- **Where:** `src/client/Controllers/CharacterController.luau` `update` (line ~559) returns at `h.Health <= 0` before `stepDive`;
  `onCharacter` (line ~675) only clears the dive state when the **new** character arrives.
- **Problem:** Esc → Reset Character (allowed: nothing sets `ResetButtonCallback`) during the lunge sets Health 0. From that frame on,
  `stepDive` never runs again, so `NetDiveVelocity` (`ForceLimitsEnabled = false`) stays enabled at the last `PlaneVelocity` for the whole
  RespawnTime (5 s default): the dead root keeps going in `diveDir` at lunge speed, and the net-wall cut (`lungeVelocity`'s
  `Court.lungeTowardWall`) is never re-evaluated, so it pushes on the wall with unlimited force. The float already handles this (`stepFloat`
  checks `h.Health > 0`); the lunge doesn't. Same gap for Health reaching 0 any other way (falling out of the world).
- **Fix:**
  1. Pure helper `DiveMath.dropOnDeath(health: number, diving: boolean): boolean` (= `diving and health <= 0`).
  2. In `update`, **before** the early return: `if h and DiveMath.dropOnDeath(h.Health, diving()) then CharacterController:DropAll() end`
     (DropAll already ends the lunge, ends the dive and clears the queue / charge; it runs once because `diving()` is false after it).
  3. Rows in `tests/Dive.spec` (where the DiveMath rows live): (alive, diving) → false, (0, diving) → true, (−5, diving) → true, (0, not diving) → false. Mutation
     (`health < 0`) must fail the `0` row.
- **Studio row (owed, lane A batch):** Play Solo, dive, reset on the 3rd lunge frame (InputInject + `Humanoid.Health = 0` via the debug
  bridge): the root's horizontal speed ≤ 0.5 studs/s within 2 frames, `NetDiveVelocity.Enabled == false`.

### Old reviews after the T-195 audit (B 3029372; Architect verdicts 3:40 AM PST Dec 5): full original text in `coord/architect/archive/REVIEWS-old-open.md` (grep the ID)
- **R-073: CLOSED** (archived).
- **R-063 — major, lane B:** fix 3 **IN CODE** behind `Bot.DiveSearch` 0 (B 31efbe5; mirror sweep dig +7.9 / side-out −6.0) → **A-187 one-team arm decides the flip.** Original text: fix 3, the **dive search**. `diveStart` is still one point, one timing and one direction, tried only when the receive is infeasible. Build `diveOptions` (several times × directions, including a pre-dive), scored like the receive options, behind a new flag `Bot.DiveSearch`. Also report the pass-distance metric. This is the human's own complaint ("even a human could dive to those spots and the bots don't even try") and the PERFECT BOTS rule applies. Phase standard + 60 × set sweep vs a9923504; flip only if dig / side-out don't drop.
- **R-069 — major, STILL OWED, lane B, after R-063:**
  - fix 2 (a reflex press when a ball comes at a bot with no call) + A-062 (a backup may dive): **part 1 (the press) BUILT behind `Bot.Reflex` 0** (B 93e18b5, CI green; hash 5afd20dc unchanged; flag 1 measured inert, 0 reflexes / 12 sets) → **R-210 CLOSED** (B 10eb9df2: yield vs reflex in the game) + **A-202** (keep it BUILT; A-062 = mode 2 next);
  - fix 3 **on the board-0 path** (`Bot.IntentBoard` is KILLED, so don't revive it): a cell whose nearest bot is taken goes to the next-nearest free bot, not dropped (BotBrain:6314);
  - fix 4 (cover holds through the dig: `setPhase("transition")` must not reset everyone);
  - fix 5 (`prevOwner` in both `BotTeam.call` sites).
  - One flag per fix; each gets its own sweep line.
- **R-077 — minor, lane B, after R-069:** item 4 (the readers use `pa.window`, not only `contactAt`) plus its entropy row. **Item 2 is DROPPED**: its premise went away (charge-0 attacks are 1 %, not 12.5 %). Items 1 and 3 are done.
- **R-068 — DEFERRED (anti-exploit: #1, #2, #6).** #4 is done and #5 obsolete. **#3 FIXED IN CODE** (C 36b77cd, CI green, 4:30 AM PST Dec 5): a per-player delay EWMA gives maxAge = clamp(delay + 0.05, MaxRewind, 0.5). At lag 0.3 ≥ 114 / 120 reports are accepted, and nothing changes under ~0.2 s. **Studio row owed (A, next batch):** lag 0.3, the root follows without fallbacks. Note for the deferred anti-exploit work: a forged-old stamp can buy at most 0.5 s of report age (the cap). Original text of #3: one-way delay > 0.25 s drops every root report. Add a per-player delay estimate, or prove with a lag-0.3 row that play still works; say which. #7 is documented behaviour, so leave it.
- **R-058 — DEFERRED** (TouchRequest budget, anti-exploit); its nit is done.
- **R-023 — minor, lane A, fold into T-181** (grounded weight): fix 1 `shuffleFeetStep` rotates about the root (`holdFeet`), fix 2 hold soles at 0.00 ± 0.03. B's pending row in RigFK.spec ("R-023 fix 2") becomes a live row in that commit. Studio: the R-020 captures.
- **R-036 — minor, lane A, fold into T-186** (defense / athletic): `PoseMath.rootLift`; B's pending row in PoseMath.spec becomes live; Studio `tools/dive_handoff` row as B wrote it.
- **R-038 — code DONE; only the 2-client look is owed** (Clients-and-Servers, lag 0.1: the non-hitter's drawn ball and hitter glide ≤ 0.05 studs per frame through press / pick / release). It goes with the human's 2-client session (REVIEWS header list).
- **Pending rows** (`tests/run` `{ pending = "R-###" }`, B): listed, never run, counted in coverage. The lane that fixes the item turns its row live in the same commit.
