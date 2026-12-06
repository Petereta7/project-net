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

### R-213 — minor (review of T-214 @ dd55f6f9, 2:10 AM PST Dec 6 scheduled run; documentation; Coder C, in the R-209 items 2 + 3 commit) — `PoseMath.Limits`' comment names ArmReach's solver as a reader of the style range; it reads `ClinicalLimits`
- **Where:** `src/shared/PoseMath.luau` ~138: "The active clamp (every reader: clampJoint, fromCFrame's branch pick, lookAt's Neck, ArmReach's solver bounds)". `ArmReach.range` (~158) reads `PoseMath.ClinicalLimits` since the same commit (your deviation, accepted).
- **Fix:** drop "ArmReach's solver bounds" from that list and add "ArmReach's solver stays on ClinicalLimits until T-208 (see ArmReach.range)". No row.

### R-212 — minor (spot-check BodyAnimator, 2:10 AM PST Dec 6 scheduled run; classes C (prediction exits) / D (exit paths); Coder A, as T-202 part 2d's neighbour, before T-202 is accepted) — a pre-started Receive shot has no exit when the touch it was started for never comes
- **Where:** `src/client/Controllers/BodyAnimator.luau` ~1502–1510 (part 2c item 6: an armed own receive pre-starts `Receive` so its contact key lands on the predicted contact, `startOneShot(..., tcLive)` → `shot.pre`), ~722–727 (a shot with `pre` gets **no** `shot.stop`), ~1338–1346 (`keepReceive`: only the touch clears `pre`). `shot.pre` is read nowhere else.
- **Problem:** the pre-start is a prediction of our own touch. When that touch never comes (a teammate or the net cord changes the path first, the buffer expires, the player leaves BumpStance or moves so the box never meets the ball), nothing ends or re-times the shot: it plays its whole timeline with no stop, so the player swings at air with the contact key on a contact that never happened, which the ordinary path (shot started at the touch) never shows. That is a ghost of the R-035 class: a prediction with an accepted exit (`keepReceive`) and no rejected / timeout exit.
- **Fix (exact):**
  1. Pure helper `ReceiveContact.prestartState(preTc, now, p, armed: boolean, sameTraj: boolean): "keep" | "drop"`: `"drop"` when `now > preTc + p.PrestartKeep`, or `armed` is false (buffer expired / stance left / disarmed by a reject), or the live trajectory is no longer the one the prediction was made on; else `"keep"`.
  2. In the receive layer's step, for a shot with `pre`: on `"drop"` clear `pre` and end the shot the way a held stance shot ends (give it the ordinary `newStop` with `ground`, so it blends back into the current hold with the normal blend-out). Stamp the trajectory identity next to `pre` when it starts (`shot.preTraj = path.traj`).
  3. A touch that arrives after the drop starts a fresh shot (today's `keepReceive` false branch), unchanged.
- **Rows:** the helper at −3 … +3 frames around `preTc + PrestartKeep` at 30 / 60 / 144 (class F: the switch time differs by at most one frame); `armed` false → drop on that frame; a new trajectory → drop; the offline drive: a pre-started shot whose ball is re-hit by a teammate 0.2 s before `tcLive` → the shot ends and the step back into the hold stays ≤ 12° / frame. **Mutant:** no drop on timeout → the timeout row fails.
- **Hash:** client pose only, unchanged.

### R-211 — minor (review of T-208 part C item 1 @ 55935796, 2:10 AM PST Dec 6 scheduled run; geometry assumption; Coder A, before item 2's tilt is wired) — the rigid platform's shared pitch step is rigid only while both shoulder pivots sit on one torso-X line
- **Where:** `src/shared/ArmReach.luau` `solveRigidPlatform` (~682–727): `pivot = shoulderPos("Right", …, pose)`, `axis = torsoCF.RightVector`, both arms get `pitch + step`.
- **Problem:** each arm turns by the same rotation R about its **own** shoulder pivot. The hand spacing changes by (I − R)·(pL − pR): zero while pL − pR lies along torso X (the rest rig, the N2 offsets: forward / up symmetric, "in" along X), but not for the T-208 addendum's "asymmetric shoulder-line tilt by offsets" (N3) or any offset that moves one shoulder up / forward more than the other. The spacing then drifts by 2·sin(step/2)·|Δ⊥| (Δ⊥ = the pivots' difference across X): Δ⊥ 0.2 → 0.14 stud at a 40° step, 0.27 at 85°, and the platform point the circle uses (one pivot) is off by the same order. Row 13 never sees it (all four poses keep the pivots on one X line).
- **Fix (exact):**
  1. T-208 item 2's tilt (ball-side shoulder up) goes through the **trunk** (Waist roll / the torso frame), which moves both pivots together and keeps them on the torso-X line. That is also the real movement (the trunk tilts; the shoulder girdle does not slide apart). Shoulder offsets the solve sees stay mirror-symmetric in Y and Z (N2's protraction / shrug are).
  2. Guard: in `solveRigidPlatform`, `skew = |(pL − pR) − axis·((pL − pR)·axis)|`; return it as a 4th value; the T-208 wiring warns once per character when `skew > 0.01`, behind BodyAnimator's existing `isStudio` gate, and the row checks it.
- **Rows (`tests/ArmReach.spec` row 13b):** a pose with shoulder offsets Y +0.1 / −0.1 → `skew` ≈ 0.2 reported and the spacing drift matches 2·sin(step/2)·skew (≤ 1e-3), documenting the limit; every T-208 pose / layer frame in the receive grid has `skew ≤ 0.01`. **Mutant:** pivot taken as the midpoint without the guard → row 13b's report row fails.
- **Hash:** client pose only, unchanged.

### R-210 — minor (review of R-069 fix 2 part 1 @ 93e18b5, 12:15 AM PST Dec 6 scheduled run; classes K (order inside one frame) / L (two claimants for one ball); Coder B, before any `Bot.Reflex` flip and before mode 2's game rows) — in the game a bot that yields its ball to a human can take it straight back as a reflex press on the same frame
- **Where:** `src/server/Services/BotService.luau` `step()` runs `yieldToHuman()` then `reflex()` (line ~2711); `reflexAdapter.claimed` (line ~1872) and `BotDriver.reflexTeam` (`src/shared/BotDriver.luau`, the `claimed(team, b.pos, g)` call).
- **Problem:** `yieldToHuman` tests the human against the bot's **task goal** (the planned contact spot) and turns the bot's task into `base`. The reflex gate then sees no teammate claim, and `reflexFree` accepts that same bot (task `base`, no `pressAt`). `claimed` tests the human against the bot's **current position** `b.pos`, which is up to a run away from the contact spot. So a bot still more than `Bot.HumanClaimRadius` (6) from the human, whose standing box the ball crosses within 0.6 s, gets a reflex press on the ball the human just claimed with the stance: the steal A-047 forbids. The sim has no humans, so the 12-set sweep can't show it. Harmless at `Bot.Reflex` 0; it must be fixed before mode 2 (a dive is a bigger steal) is measured in the game or any mode is flipped.
- **Fix (exact):**
  1. `BotDriver.reflexTeam`: call `claimed(team, p, g)` with the **entry point** `p` (the ball where this bot would play it), not `b.pos`. In `BotService`'s hook keep the same test (human in bump stance within `HumanClaimRadius` of the point, `humanReadout`). Rename the parameter `at` in `ReflexAdapter` and say "the ball point this bot would play".
  2. A bot that yielded on this ball is not a reflex candidate for it: `yieldToHuman` stamps `b.yieldedBall = <the live trajectory>` (identity of the `GetLiveTrajectory()` table); `reflexFree` (via a new optional adapter hook `yielded(id, traj): boolean`, or the Body field read directly) refuses that body while the live trajectory is the same table. A new ball clears it implicitly.
  3. The same two rules apply to mode 2 (A-202).
- **Rows (`tests/Reflex.spec`):** (a) a fake `claimed` that records its arguments → it receives the entry point, not the body position (mutant: pass `b.pos` → fails); (b) a body marked yielded on the live ball → no reflex, the same body on a new ball → reflex (mutant: drop the check → fails); (c) the existing "claimed → not" row unchanged. Flag 0 hash 5afd20dc unchanged; flag 1 sweep stays 0 reflexes.

### R-209 — minor ×3 (found by the rig-shoulders research, 8:15 PM PST Dec 5; Coder A, small, before T-208's shoulder offsets) — shoulder / limb offsets are handled inconsistently, so a pose that moves the shoulder joint would solve and draw differently
- **Status:** OPEN. **Items 1 + 4 FIXED (A 2853351f, verified 2:10 AM PST Dec 6):** `shoulderPos(side, torso, rig, pose?)` walks the hand solve's own chain; every src caller passes the pose (solve origin, reachSpheres, lean, BodyAnimator's A-172 centre); row 12 (FK pivot, sphere aim, solved hand = FK) + m7 / m8; item 4's note is in STATUS-A (about one iteration; not queued: the human picked "leave" for avatars). **Items 2 + 3 owed by C** (claimed 8209a641). Was: **split (1:05 AM PST Dec 6 rebalance):** items **1 + 4 → Coder A** (ArmReach; before T-208 part C, which moved back to A); items **2 + 3 → Coder C inside T-214** (PoseMath.mirror / clampJoint, the file T-214 rewrites). Pure + rows, no Studio. (Was: Coder C, after T-214, before T-208 part C.)
- **Where (verify each before fixing; found by reading, not run):**
  1. `ArmReach.shoulderPos` ignores a pose's shoulder offset while the hand solve includes it (`ArmReach.luau` ~109–111 vs ~250).
  2. `PoseMath.mirror` does not flip a limb offset's X, so a mirrored Right key would move its shoulder the same way as the Left.
  3. `PoseMath.clampJoint` does not clamp offsets (no bound on how far a joint may be slid).
  4. Note, no fix asked yet: `ArmReach.T062` is one blocky-avatar dump used for every avatar's arms (`BodyAnimator.luau` ~1339), while legs are read per character. Say what it would take to read the arms per character.
- **Rows:** a pose with a shoulder offset: `shoulderPos` + the solved hand agree with FK (≤ 0.01); mirror of an offset key flips X; offsets clamp at a Config bound; mutants for each.
- **Hash:** client pose only; measured, unchanged.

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
  - fix 2 (a reflex press when a ball comes at a bot with no call) + A-062 (a backup may dive): **part 1 (the press) BUILT behind `Bot.Reflex` 0** (B 93e18b5, CI green; hash 5afd20dc unchanged; flag 1 measured inert, 0 reflexes / 12 sets) → **R-210** (yield vs reflex in the game) + **A-202** (keep it BUILT; A-062 = mode 2 next);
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
