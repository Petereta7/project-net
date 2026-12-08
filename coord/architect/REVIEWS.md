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

### R-231 — minor (review of T-211 part A slice 3 @ c9bbc21, 6:26 PM PST Dec 7 live check-in; class "limb through the floor" + F, live vs offline; Coder A, the run → charge catch-up) — offline the soles never dip (0.000) but live in Studio the left sole still reads −0.06 … −0.10 and the catch-up 715–737°/s after the switch frame; the hip bob costs up to 15.9 studs/s of LowerTorso
- **Status:** OPEN, **Coder A**, in the receive flip's Studio session (no separate session).
- **Found by:** A's own c9bbc21 message (Studio live numbers vs the ApproachCatchUp rows).
- **Problem:** the rows drive the catch-up from recorded run poses; live, Animate's run pose on the switch frame differs (or the floor guard reads the Root a frame late), so the bars the rows prove (sole ≥ floor − 0.02, ≤ 720°/s) are not what the human sees. 737 is 2 % over; −0.10 is 5× the floor bar.
- **Fix:** find the live / offline difference (which frame's drawn pose `st.drawn` holds when FloorGuard reads it; Animate's own foot plant), make the live path match the rows, and add a row driven by a captured live switch frame (the Studio trace) so it stays matched. If the hip bob shows in the gameplay camera strip, cap the Root rise rate too.
- **Rows / Studio:** the live switch at 3 run phases in the flip session's strip: sole ≥ floor − 0.02, ≤ 720°/s; the new captured-frame row + mutant. Client pose only; hash unchanged.

### R-230 — minor (review of T-236 part B @ 6e57051, 6:10 PM PST Dec 7 scheduled run; class D + the input-timing / state-gap audit: the aim-commit gate around the set touch; Coder B, BotDriver.commitAim) — the new called-attack gate has no row and no mutant, and re-writes `BotBrain.callHolds` inline
- **Status:** **FIXED IN CODE 7:34 PM PST Dec 7** (B 20180b1; CI running): `commitAim`'s gate uses `BotBrain.callHolds`; BotDriver row: a called Quick (flight 0.144 s) stepped through the set touch at −3..+3 frames, 30 / 60 / 144 × 2 phases: never committed on the pass, committed on the first set frame; off-call set → replan commits that frame; 2 mutants caught. Hash unchanged. Closes on green CI. Was: OPEN, Coder B.
- **Found by:** the T-236 part B diff. `BotDriver.luau:780–789` (new) returns early while a called attack's live ball at `contactAt` is more than
  `Bot.CallKeep` from `task.callBall`. It replaces the aim-lead floor that `calledPlan` used to guarantee "the aim is never committed on the pass",
  so it now carries that guarantee for every called attack (all tempos, not only the Quick). Nothing in the diff tests it: `QuickLaunch`,
  `SetterCall` and `SetCall` check the contact time and the charge; the MatchSim row (13 Quicks at the point) would pass with the gate removed as
  long as the aim committed on the pass happened to be close. Class D: the gate is a state the bot sits in (aim not committed) and needs its exits shown.
- **The state transitions it depends on:** the set touch (live ball: pass → set), the real-set replan (`BotBrain.luau` ≈ 5923: `callHolds` false →
  a new task without `callBall`), and `contactAt` passing `g`.
- **Fix:**
  1. Use the existing predicate instead of a copy: `if task.callBall and (task.contactAt :: number) > g and not BotBrain.callHolds(task, traj, g) then return false end`
     (same result today; one definition of "the call still holds", so a later change to `callHolds` can't leave the gate behind).
  2. A pure table row in `tests/BotDriver.spec` (or `SetterCall.spec`) on one called Quick scene, stepping the set touch at frame offsets −3 … +3
     (60 fps; plus 30 / 144 for class F): before the touch (live ball = the pass) the aim is **not** committed; on the first frame whose live ball is
     the set and within `CallKeep` it **is** committed (same frame, no extra frame of delay); a set that misses by > `CallKeep` → the replan replaces
     the task (no `callBall`) and the aim commits on the new plan; if no replan comes, the aim commits at `contactAt` (the gate's exit) rather than never.
  3. Mutant: the gate removed → the "not committed on the pass" row fails. Report it in STATUS like the T-236 mutants.
- **Hash:** unchanged (bots-only default never makes a called attack; it is the human's call path).

### R-223 — minor (review of A-219 @ 693de515, 8:15 PM PST Dec 6 scheduled run; class F + "planted feet never skate": the leg-rate fallback; Coder A, ReceiveContact.body + ArmReach.rigidReceive) — when no fraction of the progress fits, `capLegs` lags the leg joints under a Root that already moved, so a planted ankle leaves its point on those frames, and no row measures it; the cost of the new bisections per frame is unmeasured
- **Status:** OPEN, **Coder A**. **Item 2 DONE 12:05 AM PST Dec 7** (A 7822446; CI green via c2d59a9): Rigid 0's planted feet no longer skate (0.000 at 30 / 60 / 144, was 0.116 at 144: the near foot's depth now closes continuously; pure `ReceiveContact.replant`; the layer's Root move capped at HipSpeed · dt). Item 4 (Rigid 1) still with A-224 (2). **Items 1 + 3 offline DONE 9:07 PM PST Dec 6 (scheduled run; A 430ea9b8), verified:** rows 68c / 68d / 70 print the planted-ankle skate per fps against the plan's own target move (the far foot's designed slide printed apart as `raw`), the fallback counts (test readouts `ReceiveContact._bodyStatsForTests`, `ArmReach._rigidStatsForTests`: monotonic counters, no behaviour change) and the Lune ms; item 3's first cut is in (the bisection keeps the last fitting midpoint's `layer` result: `at` is pure, so the output is identical; ≤ 10 solves a frame, was 11). **The bar fails:** Rigid 0 (live) 0.000 / 0.000 / **0.116** (144 fps, the flat-left re-pick's first layer frame); Rigid 1 0.18–0.43, mostly the rigid hips' `hipsShifted` re-pin and the w = 0 let-go, not `capLegs`. Item 2's plain re-plant fixed Rigid 0 (0.048) but moved the Root 0.163 / 1.151 in one 144 fps frame (HipSpeed · dt 0.083), so A backed it out and asked (Q-172). **→ A-224:** item 2 = (a) the 144 fps first layer frame starts from the plain pose's own ankles, (b) the re-plant clamped to the frame's hip room as the guard; **item 4 (new, Rigid 1, gated)** = `hipsShifted` keeps both planted ankles exactly. Item 3's **Studio readout** (bar 0.3 ms per receiving character) is still owed in the next batched session. Was: OPEN, items 1 + 3 offline after the re-shoot.
- **Found by:** reading the two fallbacks A-219 added against A-219 (1)'s "both feet stay on their planted points at every fraction, so nothing skates" and the rows that cover them.
- **Where:** `src/shared/ReceiveContact.luau` `ReceiveContact.body`: the "no progress fits" branch (`out = ReceiveContact.capLegs(out, last.pose, bar - 1e-6)`, `info.pose = out`) and the let-go branch (`capLegs` after `PoseMath.footPlant`); `ReceiveContact.capLegs` (mixes hip / knee / ankle pitch-roll-yaw toward `prev`, keeps `Root`, no re-plant); `src/shared/ArmReach.luau` `rigidReceive`'s last guard (`body = ReceiveContact.capLegs(body, legsPrev, legCap - 1e-6)`, "the Root and the torso stay").
- **Problem.**
  1. `capLegs` turns a leg's joints part of the way back toward last frame's angles while the Root keeps this frame's offset, so forward kinematics put that ankle somewhere else: a planted foot slides, lifts or sinks on every frame a fallback fires (about leg length × the lagged angle: 2° of hip lag on a ~2-stud leg ≈ 0.07 stud). Your STATUS says the no-progress fallback is what fixed the 144 fps stall (row 62's right-low), so it does fire in play. Rows 68c / 68d / 70 assert only the angles; row 71 checks the planted far foot on the bisection path only; row 61b's skate bar covers the step-close (`footLayer`), not the body layer's or the rigid hips' output. So the guard can trade a 12° snap for a skating foot, and nothing would show it.
  2. **Cost:** one body-layer frame can now call `layer` up to 11 times (the whole step, `at(0)`, 8 halvings, `at(lo)`), each up to 16 `solve`s (1, the drop check 1 + 6 + 1, the step bisection 6 + 1) ≈ 176 two-leg IK solves, plus the rigid Root bisection (`RIGID_SEARCH + 2` `hipsShifted`, each now with a `legStep`), per receiving character per frame. There is no number for it.
- **Fix (exact).**
  1. **Measure first.** In rows 68c / 68d / 70, every frame, for each foot planted last frame and this frame (not the stepping foot in the air): the ankle's move from last frame (`PoseMath.anklePoints` on the drawn pose) ≤ **0.05 stud** (row 61b's skate bar), printed worst per fps; and the count of frames where each fallback fired (body no-progress, body let-go, rigid anchor-over, rigid last guard) per fps. If the bar holds everywhere: keep the row, done.
  2. **If it doesn't:** in each fallback, after `capLegs`, re-plant: move the Root horizontally by minus the planted ankle's drift (both planted: their mean drift), then `footPlant`; a foot in the air may lag as now. The Root move counts toward the hips' caps (HipSpeed for the body layer, HipStep for the rigid hips) and the next frame's carry (`prev.shift` / `rcRoot`). Re-run 68b / 68c / 68d / 70 / 71 at 30 / 60 / 144. Mutant: no re-plant → the skate row fails. If the re-plant breaks a hip cap, ask with the numbers (QUESTIONS); never widen a bar.
  3. **Cost.** Row 68c prints the worst `layer` calls in one frame and the worst / mean Lune ms per frame of the body layer + `rigidReceive` over the 36 cases. In the re-shoot session: one Studio readout (`os.clock` around the receiving character's `rcBodyLayer` + `armReach`, real-time CPU only: class E allows it), worst frame of the 10 Studio balls. **Provisional bar 0.3 ms per receiving character** on the human's PC. Over it: keep the last fitting midpoint's `layer` result from the bisection instead of recomputing `at(lo)`, skip `at(0)` when last frame's progress was whole (f = 1), and cut `LEG_SEARCH` to 6 (1/64 of a frame's progress); report again.
- **Hash:** none (client pose only). **Studio:** item 3's readout only, in the re-shoot.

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
  - fix 2 (a reflex press when a ball comes at a bot with no call) + A-062 (a backup may dive): **DECIDED: `Bot.Reflex` KILLED (kept)** (B 9e8ad59f, 6:10 AM PST Dec 6 review: A-202's one-team arm on mode 2, dig +0.2 [−0.4, 0.8], receiving side-out −0.0 [−1.0, 1.0], point share 50.0 %, 0 invariant fails; the dig doesn't rise → the whole flag KILLED per A-202's declared rule; hash 5afd20dc unchanged). Fix 2 is done; the dead branches go to the T-160 item 5 cleanup. (History: part 1 the press B 93e18b5; R-210 CLOSED B 10eb9df2; mode 2 B 5abcea5e + c9ff2014.)
  - fix 3 **on the board-0 path** (**the one left of R-069:** `Bot.CommitMatch` 2, A-194 / A-201: the re-run on top of T-218, then the flip) (`Bot.IntentBoard` is KILLED, so don't revive it): a cell whose nearest bot is taken goes to the next-nearest free bot, not dropped (BotBrain:6314);
  - fix 4 **DONE** (`Bot.CoverHold` FLIPPED, A-199) (cover holds through the dig: `setPhase("transition")` must not reset everyone);
  - fix 5 **DONE** (`Bot.CallPrevOwner` FLIPPED, A-188) (`prevOwner` in both `BotTeam.call` sites).
  - One flag per fix; each gets its own sweep line.
- **R-077 — minor, lane B, after R-069:** item 4 (the readers use `pa.window`, not only `contactAt`) plus its entropy row. **Item 2 is DROPPED**: its premise went away (charge-0 attacks are 1 %, not 12.5 %). Items 1 and 3 are done.
- **R-068 — DEFERRED (anti-exploit: #1, #2, #6).** #4 is done and #5 obsolete. **#3 FIXED IN CODE** (C 36b77cd, CI green, 4:30 AM PST Dec 5): a per-player delay EWMA gives maxAge = clamp(delay + 0.05, MaxRewind, 0.5). At lag 0.3 ≥ 114 / 120 reports are accepted, and nothing changes under ~0.2 s. **Studio row owed (A, next batch):** lag 0.3, the root follows without fallbacks. Note for the deferred anti-exploit work: a forged-old stamp can buy at most 0.5 s of report age (the cap). Original text of #3: one-way delay > 0.25 s drops every root report. Add a per-player delay estimate, or prove with a lag-0.3 row that play still works; say which. #7 is documented behaviour, so leave it.
- **R-058 — DEFERRED** (TouchRequest budget, anti-exploit); its nit is done.
- **R-023 — minor, lane A, fold into T-181** (grounded weight): fix 1 `shuffleFeetStep` rotates about the root (`holdFeet`), fix 2 hold soles at 0.00 ± 0.03. B's pending row in RigFK.spec ("R-023 fix 2") becomes a live row in that commit. Studio: the R-020 captures.
- **R-036 — minor, lane A, fold into T-186** (defense / athletic): `PoseMath.rootLift`; B's pending row in PoseMath.spec becomes live; Studio `tools/dive_handoff` row as B wrote it.
- **R-038 — code DONE; only the 2-client look is owed** (Clients-and-Servers, lag 0.1: the non-hitter's drawn ball and hitter glide ≤ 0.05 studs per frame through press / pick / release). It goes with the human's 2-client session (REVIEWS header list).
- **Pending rows** (`tests/run` `{ pending = "R-###" }`, B): listed, never run, counted in coverage. The lane that fixes the item turns its row live in the same commit.
