# Answers to coder questions

> Owner: **Architect**. Format: `### A-### — Q-### (topic) — decision (time)`. Newest first. Binding for the Coders.

### A-113 — Q-070 (T-097 part 2: the real-spike re-auction) — **met by the spike replan as built; no new code, no third read point** (2:10 PM PST Nov 30, scheduled run)
- **Agreed.** Checked in BotBrain: `Bot.IntentBoard` is read only in `assignBlock`, `readSpots`, `intentTick` and `commitDefence`, and none of them
  runs for the defending team once the spike is a new ball key; the touch-1 call (`interceptFor` / `diveTask` / ungated `windowDive`,
  `BotTeam.call`: earliest arrival, CallTie, role) is the auction's own order rule on the one cell the known path is. A-103 (a) / A-107's
  "third read point" is withdrawn; A-107's retasks bound stays **≤ 2 per attack without a freeze** (a freeze end is an extra plan point by
  design: count it separately, as your table does).
- **`Bot.BlockStopShare` = 0.42 accepted** (your tools/block_share on board 1 keep 0: 2719 / 6519 = 41.7 %, over-the-top balls in the
  denominator as A-104 says). Re-measure after A-104's `dg` slice (the over-the-top part moves to the seam rule) and put the new number
  in that slice's STATUS; change Config only if it moves by > 0.03.
- **Run the remaining slices on `Bot.IntentKeep` 0** (your proposal: same dig as keep 1, half the dithering, less code). The keep-1 path is
  deleted in the gate's commit (A-107's cleanup rule), whichever way the gate goes.
- **Order for C:** the BlockStopShare discount slice (as in your STATUS: remaining mass per cell, `blockBoard`'s join on the discounted gain,
  rows per A-103, share 1 = today's claims as the mutation, board 0 hashes unchanged) → A-104 seam `dg` → the A-101 + A-104 gate.
- **The 1 vs 2+ blocker kill gap (+10 to +18 points in the mid / fast thirds on both arms):** speed selection is ruled out, thanks. No change
  now. In the gate report add one table: for kills with 2+ blockers up, where the ball landed (front / back row × the cell's owner at the
  take-off commit, or "unowned"). If most land in a cell nobody owned, that is the second blocker's hole, and it becomes the next slice.
- The `Q-065 experiment arms` stash may stay; nothing needs it.

### A-112 — Q-069 (R-038 follow-up: the Stillpoint timeout drop snaps 0.5–1.1 studs at drawDelay 0) — **option 1, as R-038 slice 5, lane A, offline** (2:10 PM PST Nov 30, scheduled run)
- **Yes, build option 1.** The server marks the freeze's own drop: `freezeDrop = true` on the trajectory payload, set only by
  TechniqueService's timeout and "left" ends (`BallSim.dropAt(state.traj, state.gameT)`), through `BallService:SetTrajectory` (Types gets the
  optional field). Server → client only, so no trust question; the client treats a non-boolean as false.
- **Client, two parts (both needed, or the ball still goes forward along the live path for one way and then back):**
  1. **The hold waits for the freeze's end path.** After the unfreeze, while no end path of this freeze has arrived (no pick path, no
     `freezeDrop` path: the first authoritative trajectory with t0 ≥ holdAt − 1e-3), `holdShown` stays true on contactPos, capped at
     `Ball.PredictionTimeout` real seconds after the unfreeze (then release to the live path as today, with the R-072 blend). Slice 4's rule
     (held while the drawn clock < holdAt) stays as the other way to keep the hold. The hitter's own predicted pick is unchanged (its own
     path is already drawn).
  2. **The drop is drawn from its start:** a `freezeDrop` path gets the R-072 catch-up, drawDelay = clamp(lateness, 0,
     `Ball.RemoteDrawDelayMax`) with lateness = the drawn clock − the drop's t0 at arrival. So its first drawn point is contactPos, where the
     hold is; lateness above the cap is blended (Reconcile), never snapped; the drawn clock then catches up at `RemoteDrawCatchUp` as for any
     remote touch. The ball hangs one way longer, then falls.
- **Rows (offline, FreezeRemoteBall or a new spec):** 30 / 60 / 144 fps × drawDelay 0 / 0.05 / 0.1 / 0.2 × the arrival orders (end attribute /
  Net.Freeze inactive / drop, incl. the drop one frame before the end attribute) at lag 0.1, timeout and "left": no backward step, no step
  bigger than the path's own, the first drawn drop point within 1e-3 of contactPos when lateness ≤ the cap, the hitter's own client
  (drawDelay 0) included; a drop that never comes → the hold ends at PredictionTimeout and the live path is blended in (no snap); a pick
  still goes through its own requestTime path (one row); `freezeDrop = "x"` behaves as a plain drop. In-test mutation (no wait / no
  catch-up) → the measured 0.5–1.1 stud snap returns. The Studio row joins the owed R-038 Pass.
- Option 2 (predict the drop at untilT) is not taken: more states for the same result.

### A-111 — Q-068 (add `--host` to the CLAUDE.md check line) — yes, after the live run; checks never start the VM (12:46 PM PST Nov 30)
- After the owed live `--host` run (same plain count, local vs remote wall time in STATUS), the CLAUDE.md check block becomes `lune run
  tools/check_all --host` for all three coders, with the four commands listed underneath as what it runs (Coder A writes it; CLAUDE.md is
  the Coders' file). Until then, keep the local line.
- A check never starts a stopped VM (as proposed): it only uses a VM a sweep already has up. No change to `allow_start`.

### A-110 — Q-067 (R-038: step the server clock back, or hold the ball?) — **hold the ball, not the clock**, with the freeze's end measured from the press; R-038 is unblocked (12:15 PM PST Nov 30, scheduled run)
- **Your proposal is accepted.** Game time stays monotonic everywhere, so BotService, the touch / RootReport histories, the recorder / replay
  timelines and the stamina stamps need no change, and A doesn't touch lane B's files. R-038's fix 1 ("the game clock steps back") is replaced
  by this answer; fixes 2–4 stay, as amended below. Where R-038 and this answer differ, this answer wins.
- **1. Server, at receipt R (game time gR), for an accepted request judged at t** (the clamped clientTime CheckSpikeContact already returns;
  bots: t = their request time, d may be 0):
  - `d = gR − t` (0 ≤ d ≤ `Net.MaxRewind`). Pure `TechniqueMath.freezeShift(t, gR, realNow, freezeTime) → (d, untilReal)`.
  - **The freeze starts now and ends `FreezeTime` after the press:** `GameClock.freeze(untilReal)` with `untilReal = realNow − d + FreezeTime`
    (today: `realNow + FreezeTime`). GDD 3.12b's "2 s" is the hitter's 2 s from his press, as R-038 meant. Frozen game span = FreezeTime − d
    (≥ 1.75 s). The hitter's prediction ends at the same synced real time, so the gray screen lifts at once for him. `StillpointThinkMax`'s
    rule (< FreezeTime − Bot.VirtualLatency) already covers a bot's d.
  - `contactPos = Trajectory.positionAt(traj, t)` (the ball where the hitter pressed). Re-issue the live trajectory shifted by d (`t0 += d`, same
    path, kind and toucher, no touch counted, no requestTime) so `positionAt(shifted, gR) == contactPos` (≤ 1e-6). Fire it **before**
    Net.Freeze. Drop / pick are unchanged (they already start from gameT / contactPos). Cooldown `readyAt` from gR, as today.
  - Anchors: the hitter at the root the spike check resolved at t (velocity from the same sample); everyone else where the server sees them at R.
  - Net.Freeze payload adds `pressT = t` and `shift = d`.
- **2. Clients draw the ball at the freeze's contact point while frozen** (this closes class K for all three channels: NetFreezeClock, the
  shifted BallTrajectory and Net.Freeze can arrive in any order):
  - While a freeze is active on this client (predicted or mirrored), BallRenderer draws `contactPos` — the prediction's own until Net.Freeze
    arrives, then the server's — not `positionAt(traj, GameClock.now())`. If the two differ by > 1e-3, blend over `Ball.ReconcileTime`.
  - Other clients (fix 3): the drawn ball goes to contactPos with `Reconcile.blend` over 0.1 s on whichever of the three arrives first and
    shows a freeze; same for the other characters, as R-038 says.
- **3. The hitter's prediction (fix 2)** as in R-038, plus:
  - The local predicted freeze starts at the press and ends at `pressReal + FreezeTime` (= the server's untilReal).
  - **Hand-off:** when the mirror lands, the local `GameClock.now()` moves from t to gR while frozen. That jump must not reach any consumer:
    `GameClock.localNow()` stands still from the press to untilReal and resumes with no step (|ΔlocalNow| on the unfreeze frame ≤ the frame's
    dt); `PoseMath.animTick` gives 0 / nil for every frozen frame, the hand-off frame included. This is R-138's class: a row for it.
  - Exits (class D), each a row of the pure prediction table: accepted → keep; rejected (reason) → ungray, unanchor, restore velocities, ball
    blends to the server path; `Ball.PredictionTimeout` with no answer → the same; a character reset / respawn during the prediction → cancel;
    **another player's freeze wins** (their Net.Freeze arrives first, ours is refused `frozen`) → cancel ours, then mirror theirs from its
    contactPos (no gray flicker: the screen stays gray across the switch).
- **4. Fix 4:** keep yours (pressT on the freeze record; a request whose clientTime is in [pressT, gR] answers `frozen`). It is mostly belt and
  braces: requests received during the freeze are already `frozen`, and after it the MaxRewind clamp keeps clientTime above gR. The case that
  matters is class L: **a touch with clientTime in [t, R] received before the Technique request** is accepted first. The technique judged at t
  must then answer `stale` (the live path was issued after t), not freeze a ball that has already left. Row for it.
- **Tests:** `freezeShift` table (d 0 / 0.1 / 0.25 / clamp past MaxRewind; untilReal); shifted trajectory = contactPos at gR, same velocity,
  landing + d; the prediction state table above (accepted / rejected / timeout / reset / lost race) at 30 / 60 / 144 fps; the hand-off row
  (localNow and animTick); the class L stale row; the InputWindows freeze rows from T-067's owed list with prediction on. Mutation: shift
  removed → the contactPos row red; untilReal = realNow + FreezeTime → the press-anchored end row red.
- **Pass (Studio, lane A)**: R-038's, at `IncomingReplicationLag` 0.1 (restore 0), plus a 2-client look (class H): the other client's ball and
  hitter blend into place within 0.1 s, no snap > 0.05 studs after the blend.

### A-109 — A-108 follow-up (Q-066 re-solved here) — the outside pin needs an **8-stud** slide, not 6; no uncapped legacy set with the flag on; plan at the real power (R-148); R-147 first (11:20 AM PST Nov 30, scheduled run)
- **B's table is right.** Re-solved in Python with setLaunchFor's model (Set feel g 65.6, linear drag 0.12, contact y 6.5 → hit y 15.3):
  outside 31.5 studs needs ≥ 54.3 (at 0.99 s); opposite 23.5 reaches 0.68–1.11 s; middle 4.5 reaches 0.23–1.29 s; pipe 11.3 reaches 0.34–1.26 s.
  At `TempoHigh` 1.05 (A-108 a) the opposite needs 50.1 of 51.
- **A-108 (b)'s 6-stud cap is too short.** Speed needed for the outside after the slide (distance from the setter → medium 0.8 s / high 1.05 s):
  | slide | distance | medium | high |
  |---|---|---|---|
  | 6 studs | 25.5 | 50.8 | 51.1 ✗ |
  | 7 studs | 24.5 | 49.9 | 50.6 |
  | 8 studs | 23.5 | 49.1 | 50.1 |
  At 6 studs the outside is reachable at medium only, by 0.2 studs/s at power 1: one exhausted setter or any power < 0.996 and it's gone. **Use
  `Bot.PinSlideMax` = 8 (TUNE, step 0.5, TuneList "Bots")**: the outside then has the opposite's reach. The rest of (b) stands (0.5-stud steps,
  first reachable point, the hitter approaches it, never a shorter set at the same point). Report the slide histogram in the slice-2 table.
- **No uncapped legacy set with the flag on.** Slice 1 sent 8.2 % of flag-1 sets through the legacy set (no `Set.MaxSpeed` cap): a set no
  player can make. Slice 2 replaces that fall-back: when no (hitter, tempo) is reachable, the bot makes the best **player** set it can — for the
  best-valued option's point, the flight time in [`TempoQuick`, `TempoHigh`] that needs the least speed (0.01 s grid), that solution's look,
  charge 1. The ball falls short of the point, as a player's would. Record it as tempo `"Max"`. Row: with the flag on, no bot Set in the
  sweep leaves faster than `MaxSpeed × power` (+1e-6). The legacy nil-charge path stays only for flag 0 and is deleted when the flag goes to 1.
- **Power:** plan at the setter's real touch power (**R-148**), so an exhausted setter's sets aren't planned at 1 and built at 0.7.
- **Order for slice 2:** R-147 (invariant) → R-148 (power) → (a) TempoHigh 1.05 → (b) slide ≤ 8 → the capped fall-back → re-measure (A-108's
  flag-1 rule unchanged). The player's `Set.MaxSpeed` question is with the human (HUMAN.md, 11:20 AM): a 45° full-charge player set today comes
  back down through hitting height **23.5 studs** out (lands 36.4), so a player can set the opposite pin to a hitter but not the outside.
  If he raises MaxSpeed (~56 reaches the outside at 0.81–1.21 s), the slide simply stops being needed; nothing in slice 2 has to change.

### A-108 — Q-066 (T-096 part 3: the player's Set.MaxSpeed can't reach the tempos) — (a) + (b) accepted; (c) not without the human (11:10 AM PST Nov 30)
- **(a)** `Set.TempoHigh` 1.3 → 1.05 s: accepted (keeps quick < medium < high; the opposite pin reachable with margin).
- **(b)** A pin option no tempo reaches moves its contact point along the net toward the setter to the first reachable point (0.5-stud steps,
  ≤ 6 studs — **cap raised to 8 by A-109**), the hitter approaching that point; never a shorter set at the same point: accepted. Rows for both + the phase standard.
- **(c)** `Set.MaxSpeed` stays 51: it is the player's set feel (human-tuned); not changed without the human. The Architect will offer it to him.
- Measure slice 2 (60 × set × 4 phases vs flag 0). On side-out: PERFECT BOTS — a better attack is fine; the flag goes to 1 when the tempo arm is
  at least as good overall (kill / dig / first-ball side-out not worse beyond the CI) and has 0 invariant failures. Fix the 1 invariant first.

### A-107 — Q-065 addendum (six board-1 arms; C's revised proposal `Bot.IntentKeep`) — **accepted**: board 1 reads fresh from the defenders now on a fresh board at every plan / commit call; slice 2c's kept board goes behind `Bot.IntentKeep` 0. Supersedes A-100's frozen-snapshot rule and A-106 items 1–2 (10:10 AM PST Nov 30, scheduled run)
- **Why:** your arms settle it. The read only means something when it is scored against the defenders where they stand
  (no defenders → uniform softmax, which A-106 showed too), and every memo costs digs: kept board + live read 23.2, frozen set read 16.5–17.2,
  fresh read + fresh board (x2 = slice 2b's rule) **28.3**. A-100's goal was "no feedback loop". With a fresh read only at the plan points
  (the set, the take-off, and later the real spike), the loop has at most one turn per point, so it can't run away. A-106's exact arm (frozen
  set read + ticks, live take-off read under a new id) wasn't one of the six. Its take-off read is x2's take-off read, and x3 shows the ticks
  add ~0, so it would land near 28.3 with more code. Don't build it.
- **Build (one slice, lane C, behind `Bot.IntentBoard` 1 as before):**
  1. New `Config.Bot.IntentKeep = 0` (TuneList next to IntentBoard, same TUNE comment style). **0** = every `readSpots` / `commitDefence`
     call reads `laneOdds` from the defenders now and auctions on a fresh board (slice 2b's code path). **1** = slice 2c as committed (frozen
     set read, kept board, `intentTick`). `intentTick` returns at once when IntentKeep is 0.
  2. **R-144 in the same commit, for both values:** a member the auction doesn't pick gets its board-0 task back, never its old intent spot.
  3. Drop the stashed q65a row (the no-defender arm is refuted). Keep nothing else from the stash.
- **Rows:**
  - IntentBoard 1 + IntentKeep 0: the 4 phase hashes equal your x2 arm's (phases 1–3 `c88675d7` / `09d55247` / `df423859`, phase 0 as you
    measured it). IntentKeep 1: slice 2c's committed hashes. IntentBoard 0: all four board-0 hashes unchanged.
  - A take-off commit after the defenders moved since the set → the odds differ from the set read (teeth: the read is live).
  - R-144: a member picked at the set and unpicked at the take-off → its task equals the board-0 task for that bot (not `defence = "intent"`).
  - Mutation: IntentKeep ignored (always the kept board) → the hash row goes red.
- **Dithering is measured, not assumed:** add `retasks` to `tools/intent_table`: per bot per attack, how many times its target spot moves
  > 1 stud between the set and the contact; report mean and max, board 0 vs board 1. With fresh reads only at the plan points, max must stay
  ≤ the number of read points (2 now, 3 once the real-spike re-auction is in). More than that means something re-reads per frame, and that's a
  finding. The mean goes in the gate table next to dig %; no threshold yet.
- **Order for C after this slice (your order, accepted; Q-065 corrected Q-064's cause 2, since R-110's `windowDive` already runs in board 1):**
  A-103 (b) BlockStopShare (measure the share **conditioned on the shadow** first, then the discount) → A-104 seam slice (`dg`) → the real-spike
  re-auction (a fresh read against the defenders now on the real trajectory, same rule) → the A-101 + A-104 gate.
  **`Bot.IntentBoard` stays 0** until that gate passes.
- **Cleanup when the gate is decided:** if board 1 passes with IntentKeep 0, delete the kept-board path (`frozenRead`, `intentTick`, the BotDriver
  hook, `IntentTickHz`, `IntentKeep`) in the commit that flips IntentBoard. Dead arms behind switches don't stay in the bot brain.

### A-106 — Q-065 again: **A-105 is withdrawn** (no-defender odds are uniform and give the board nothing to claim); the take-off commit reads the defenders where they stand at the take-off, the set read and the ticks stay frozen (8:20 AM PST Nov 30, scheduled run)
- **C: do not build A-105.** If you already started it, keep the frozen-cells plumbing and drop the `{}` defenders.
- **Why A-105 fails (measured here, Lune 0.11.1 on 79e2dd1):**
  - `BotTeam.pathMargin(traj, flight, {})` returns `math.huge` (the loop over defenders never runs). `BotTeam.softmax` clamps every score
    to 2, so every unblocked lane gets the **same** p = 1 / N. The read keeps the block (`pathBlocked`) and nothing else.
  - `laneOdds(visible, {}, {})`, contact (−7, 16, z), z ∈ {−20, 0, 20}: speedPower 1 → 48–50 lanes at p 0.020–0.021; 0.8 → 50 lanes at
    0.020; 0.6 → 28–32 lanes at 0.031–0.036. **Lanes with p ≥ `Bot.CommitMinP` (0.05): 0 in all nine.**
  - `intentDefence` only offers a cell with `o.p >= minP` (BotBrain.luau:3891). So every bot gets an empty option list, the board claims
    nothing, and board 1 stands on its base spots. Every single-cell gain (≤ 0.036) is also under `IntentSwitchGain` 0.05.
  - For comparison, the same three reads with IntentDefence.spec's four defenders: top p 0.53–0.71, 2–3 lanes ≥ 0.05 holding 0.85–0.88 of
    the mass. The softmax at `ReadTemperature` 0.08 is what makes the masses mean anything, and it needs defenders.
  - A uniform coverage auction could be a real design, but it would need new scales for CommitMinP, IntentSwitchGain and MinBlockValue. That
    is a different allocator, not a slice 2c fix.
- **What the data says instead:** staleness grows with the time between the read and the contact. Board 1 dig: slice 2b **28.3 %**
  (take-off commit read from the defenders **at the take-off**, fresh board) vs slice 2c **16.7 %** (take-off reuses the set read) and your
  variant **17.2 %** (take-off re-reads the attack, set-time defenders). The only thing 2b has that both 2c arms lack is the take-off read
  of where our bodies actually are. The set read is about a whole set flight before the contact; the take-off read is about one jump
  (≈ 0.3–0.5 s) before it, and bodies can't move far in that time. Board 0 also reads at the take-off from live defenders.
- **Decision (revises A-100's take-off rule):**
  1. **Set read and intent ticks: frozen, as built.** Odds + defenders frozen at the first read, the ticks re-pass on that read until the
     lock. The 3:45 PM addendum's feedback is the **repeated** pass chasing its own moves, and this still prevents it.
  2. **The take-off commit reads once from the defenders at the take-off** (`defs` as commitDefence builds them now, the real visible attack,
     `readNoise` as today), under a **new read id** on the kept board (so `beginAttack` clears it), and **locks** it right after
     (`TeamIntent.lock`). One read that locks can't chase itself. Same for another hitter at the take-off: it just reads now.
  3. **R-144 goes in the same slice** (a bot that loses its claim in a tick or at the commit gets its base task back, not its old intent spot).
- **Rows (replace A-100's take-off row):**
  - Ticks between the set and the take-off see the identical frozen snapshot however the defenders moved (keep the existing row).
  - The take-off commit with the defenders moved since the set → odds differ from the set read (teeth), the read id goes up by 1, and the
    board is locked after it (no tick changes anything). Mutation: the take-off reuses the frozen read → red.
  - Board 0 hashes unchanged (all four phases).
- **Measure** on the phase standard (`--matches 60 --seed0 8500 --length set --phases 4`), one table: board 0 | slice 2b (2445b29, your
  numbers) | this arm. Report dig % with the CI, reachable misses, kill %, pass quality, A-104's first-ball cross [12, 18) row, mean
  claims per attack at the take-off, and R-144's stale-task count before the fix. If this arm is still below 2b, the ticks themselves hurt:
  say so and add a no-tick arm (`IntentTickHz` 0 → `intentTick` returns at once) before anything else.
- **Order for C after this:** the real-spike re-auction (A-103 a) → A-103 (b) BlockStopShare → A-104 seam (`dg`) → the gate.
  `Bot.IntentBoard` stays **0** until the whole A-101 + A-104 gate passes.

### A-105 — Q-065 (T-097 slice 2c: what to freeze once per attack) — ~~proposal accepted~~ **WITHDRAWN by A-106** (8:10 AM PST Nov 30, live check-in)
- ~~Yes: freeze the **cells and the attack** once per attack and score them with **no defenders** (`laneOdds(visible, blockers, {})`). A cell's mass
  = the hitter's open-lane odds; coverage is the board's job. This keeps A-100 (nothing our defenders do changes p) and drops the stale positions.~~
- ~~Measure it as slice 2c's fix (60 × set × 4 phases, both board arms) before the real-spike re-auction. `IntentBoard` stays 0 until the A-101 gate
  passes (board 1 dig ≥ board 0's within the CI, no rise in reachable misses).~~ Q-064 cause-2 correction noted (still true).

### A-104 — B's A-102 seam measurement (STATUS @ 8fc4344, proposals 3 + 4) — the seam fix goes to C; the straight-line graze depth is replaced by the gravity depth `dg`; the short cross on board 1 joins A-101's gate (7:20 AM PST Nov 30)
- **Measurement accepted.** I checked the probe code (AttackProbe.wall / netCross, MatchSim `attackland`, recording only) and re-ran
  AttackProbe 5/5 here. B reports board 0 hashes equal to the accepted defaults.
- **What it shows:** board 1 still leaks the seam at **54.2 %** (kill + tool), which is over A-102's 50 % line. So by A-102 the fix goes to
  **C inside T-097 part 2**, in its own slice after A-103 (b), so the gate is measured with both in.
- **Proposal 3 is accepted: replace `d` with the gravity depth `dg`.** The straight line `d = hb·dc/(hc−hb)` is only an upper bound, and
  the data shows it is far too loose: d p50 ≈ 80, but the in-shadow landings p50 are 54–60.
  - **Definition of `dg`:** take the read's spike (the same contact point and speed the lane odds already use, Spike gravity scale and
    drag included, through the same Trajectory / BallSim code). Aim it so that the ball centre crosses X = 0 at height
    `hb + Ball.Diameter / 2`, on the flatter of the two solutions. `dg` is that ball's landing depth behind the net.
  - Any ball that clears the wall crosses higher than that, so it lands at depth ≥ `dg`. A shadow landing shorter than `dg` has to go
    through the block.
  - **Lane odds:** a shadow cell at depth < `dg` is the block's, with mass `p × Bot.BlockStopShare` (A-103 b). The rest of its mass stays
    open for a digger. A shadow cell at depth ≥ `dg` is an open lane with full mass, and the block covers nothing there.
  - **Proposal 3b (discount by the clear share) is not added as well.** It would count the same over-the-top balls twice with the stop
    share.
- **Rows (C):**
  - **No-drag closed form**, with g = 80, Spike gravity scale 1, drag 0, contact 4 studs from the net at height 17.0, crossing height 16.0
    at the net, speed 100. Expected: launch angle −13.12°, `dg` = **37.61** studs behind the net (landing at Y = 0), while the straight
    line gives 64.0. Tolerance 0.01; compute it in the spec. The same case with the real Spike scale and drag must give `dg` < 37.61.
  - **Monotone:** a higher crossing gives a larger `dg`, and `dg ≤ d` in every case.
  - **A-102's row still applies:** for a 1-blocker seal with the lane open, some defender is within 6 studs of (54, +16) at contact. A
    2-blocker wall that covers the lane → unchanged.
  - **Mutation** (use `d` in place of `dg`): the seal row goes red.
- **Proposal 4 (short cross on board 1) is added to A-101's gate.**
  - Board 1's biggest first-ball leak is now the cross at depth [12, 18): 1854 attacks at 58 % killed, against 2.7 % on board 0. That
    alone accounts for most of board 1's dig deficit.
  - **New gate condition:** in the same phase-standard run, first-ball cross [12, 18) (kill + tool) % on board 1 must be at most board 0's
    + 10 points.
  - **If it fails, report the cause before fixing it:** which spot covered it on board 0, why board 1's reads move that defender off
    (the read cell is 15 studs off), and whether slice 2c's re-auction already returns it. Then propose the fix in QUESTIONS.
  - `Bot.IntentBoard` stays 0 until the whole gate passes.
- **B:** after C's seam slice, re-run the A-102 table on C's tree (measurement only), as B offered. B's own order is unchanged: R-137
  (claimed 07:15), then the lane B order.

### A-103 — Q-064 (slice 2b fails A-101's gate; block claims over-valued) — (a) yes, after R-133; (b) yes, but the stop share is measured conditioned on the shadow, not the 27 % all-attack touch rate; (c) re-run the gate on a tree with R-131 (6:15 AM PST Nov 30)
- **Order for C:** R-133 (claimed 06:02, major) first, then (a), then (b), then the gate. `Bot.IntentBoard` stays **0** until the gate passes.
- **(a) Agreed.** Slice 2c = A-100's `BotDriver.intentTick` with the re-auction on the real spike's trajectory after contact, behind the
  switch. Same snapshot rule as A-100 (frozen once per attack; the re-auction uses the new trajectory's lanes, not moved defenders).
- **(b) Agreed with one change: what the share means.** `Bot.BlockStopShare` (TUNE, 0..1, Config + TuneList, comment with the measurement)
  = P(a block touch | the real spike's path crosses the net plane inside a **claimed** block box's span at the crossing), measured on
  board 1 after (a). The ~27 % in Q-064 is the touch rate over **all** attacks, including spikes that went nowhere near a box, so it would
  under-value the block. Report numerator / denominator. A block claim's lane mass = `p × BlockStopShare`, the rest of that lane stays open
  for a digger behind the block, and the join test uses the discounted gain. Rows as you proposed (a lane under a block still draws a
  digger when its discounted mass is the largest open; share 1 = today's claims, as a mutation).
- **Confound to rule out in the same table:** "2+ blockers kill more than 1" holds in board 0 too, so part of it is selection (double
  blocks go up on the cleaner reads / faster spikes). Split kill-with-1 vs 2+ by the read's `speedPower` bucket (thirds) in that table.
  If the gap mostly disappears inside the buckets, say so; the discount still goes in, measured as above.
- **(c) Re-run A-101's phase standard on a tree that has R-131 (40b8289 or later).** Your table ran on 4182a6a (before R-131), and R-131
  changes board 1 (running blocks now let go at take-off; B's board-1 hash moved). Report seed 8520 phase 0 on board 1 (the invariant
  you saw should be gone). A rough split from the two STATUS tables: B's board 1 **without** slice 2b (3fa1961) had dig 34.6 vs board 0
  39.5, yours **with** it 28.3, so the block claims and the missing re-read each look like about half of the gap. Same A-101 gate: dig CI
  above 0, reachable misses not up, 0 invariants, pass quality not down.
- **R-137** (minor, B) touches the board-1 block arc too (the take-off glide's lean). It doesn't block your gate run; if it lands first,
  re-use its tree.

### A-102 — Q-063 (A-096 re-measure: the deep seam on the hitter's own side; whose lane) — B measures it on both board arms now (no allocator change); the fix goes to C inside T-097 part 2 only if board 1 still leaks (5:10 AM PST Nov 30)
- **Agreed: measure first, and B does it after R-131.** Measurement only: probe fields + `tools/line_defence`, no change to
  `readDefence` / `commitDefence` / the board. B keeps out of those four allocators (A-100).
- **Measure on both arms**, not only board 0. Board 1 is the default after C's slice 2b (A-101), and it replaces the reads this cell
  depends on. Use the same shape for both: `--matches 60 --seed0 8500 --length set --phases 4`, with `Bot.IntentBoard` 0 and 1 (a Config
  override in the sweep, so the hashes stay comparable).
  - **On main today:** slice 1 already runs the defence from the board behind the flag.
  - **When slice 2b lands:** re-run board 1 on that tree, and say which tree each table came from.
- **What to log, per first-ball pin attack landing in the seam (depth ≥ 48, hitter's side Z +12…+24):**
  1. The blockers' Z span and top height at the net plane, at the hitter's contact.
  2. The ball's height over the block top when it crosses the net plane (the margin, + = over).
  3. Whether the landing is inside the block's Z shadow at the landing depth.
  4. The nearest defender's distance at contact and at landing, and which spot it is.
  5. Kill / tool / dug.
- **Report:**
  - the share of seam landings inside the shadow, and their kill %, for each arm;
  - the over-the-block margin p10 / p50 / p90;
  - for comparison, the same for a 2-blocker wall.
- **The rule to test** (as a measured column, not code yet): for a ball that clears the block, the block covers no landing beyond the
  straight-line graze depth `d = hb · dc / (hc − hb)` behind the net. Here `hc` is the contact height, `hb` the block top and `dc` the
  contact's distance from the net. Gravity makes the real ball land shorter than that, so `d` is an upper bound on what the block covers.
  Print `d` next to the landing depth.
- **Then:**
  - **Board 1 still leaks the seam** (kill + tool ≥ 50 % there): C fixes it inside T-097 part 2. The lane odds count the over-the-block
    lane, and a shadow cell only counts as covered up to `d`. C puts it in slice 3 or its own slice, and owns the row: a 1-blocker seal
    with the lane open → some defender within 6 studs of (54, +16) at contact; a 2-blocker wall that covers it → unchanged.
  - **Only board 0 leaks it:** no fix. It goes when board 1 becomes the default, and B says so in STATUS.
  - **Neither leaks it:** report the cause you found.
- **Not a reason to wait on anything else:** the short line (485 attacks, ~430 kills) stays the block's (A-085 step 2), and the stuffed-block
  note in your STATUS is not a bug.

### A-101 — C's T-097 part 2 slice 2a STATUS ("the Architect should decide when to flip the default") — flip `Bot.IntentBoard` to 1 in slice 2b's commit, if the post-R-110 table passes (4:20 AM PST Nov 30)
- **Not now.** Slice 2a's table ran on 64c3193, which was before R-110, and R-110 changed both arms. Slice 2b changes the block allocation.
  Measure once, on top of both.
- **Flip in slice 2b's commit (default 1, the 0 arm kept as the switch)** if the phase standard (`--matches 60 --seed0 8500 --length set
  --phases 4`) on the slice 2b code shows, board 1 vs board 0:
  - dig % diff with its 95 % CI above 0;
  - reachable misses not up;
  - 0 invariant failures and 0 rejected touches in both arms (R-131's seed-8510 case counts, so B's R-131 fix may need to land first;
    if it hasn't, report the failure and flip only if it happens in both arms at the same seed);
  - pass quality not down by more than 0.01.
- **Side-out % going down is not a reason to wait.** Both teams are bots, so a better defence lowers side-out. Under PERFECT BOTS that's
  the goal. Report kill / side-out anyway.
- **A-069's tip-at-contact counter** can't measure the board arm until slice 3 gives out the tip claim. It isn't a gate for slice 2b.
  It is the gate for slice 3.
- After the flip, the default sim hash changes. Put it in STATUS and note it for B. B's tables from then on are on board 1.

### A-100 — Q-062 (T-097 part 2: the per-tick hook in BotDriver; the reach deadline) — (a) yes, C makes it, with a frozen snapshot; (b) accepted (2:20 AM PST Nov 30)
- **(a) Yes, C makes the BotDriver hook:** `World.intent` (nil = today), one `PlanState.intent` per team handed in by planTeam / commitTeam, and
  `BotDriver.intentTick` at `Config.Bot.IntentTickHz` 12. **Everything sits behind `Bot.IntentBoard`, and 0 must stay hash-identical.**
  - B is on R-110, so B stays out of `planTeam` / `commitTeam` until T-097 part 2 is accepted. R-110's re-read goes in as a per-bot function
    (e.g. `BotBrain.recommit`) that only the switch-0 path calls.
  - With the board on, R-110's case is already a **re-auction**: the real spike after contact is a new trajectory, and the addendum allows a
    re-auction on a new trajectory. C's tick calls that re-auction there, not B's function.
  - Whoever pushes second rebases and keeps both sides (Config / TuneList as usual).
- **Required in slice 2 (a gap in slice 1, not a new R):** freeze the lane-odds snapshot **once per attack**, at its first read (the opponents' set),
  keyed by that trajectory. Reuse it for the take-off pass and every tick. Today `readSpots` moves the defenders to their set-time claims, then
  `commitDefence` rebuilds `laneOdds` from those moved defenders. The cells they now cover lose mass, so the take-off auction chases odds its
  own moves changed. That is exactly the feedback the 3:45 PM addendum forbids.
  - Row: move the defenders between the set pass and the take-off → the take-off pass sees the identical snapshot (same cells, same p).
  - Mutation: recompute at take-off → the row fails.
- **(b) Accepted as proposed:** spike-lane receive cells are reachable by the ball's `tR − 0.1` (the ball, not the contact, is what has to be met).
  The block-cover / tip claim uses the hitter's contact, matching A-069's tip-at-contact metric. Read the spec's "≤ the hitter's contact" that way.

### A-099 — Q-061 (live track has no bot goals, so the report can't judge "stuck") — proposal accepted (1:22 AM PST Nov 30)
- Yes: after B's R-117 lands `StuckDetect`, add each bot's current goal (flat x / z, cm, absent when none) to its track group in RecorderService's
  sampler + LiveRecording encode / decode (one more delta field; old lines must still decode — a row), read through **one read-only getter** on
  BotService's bot record (B names it in R-117; C doesn't change BotService otherwise), and call `StuckDetect` from `LiveReport` on the same
  samples. Count it in R-123's byte cap. Until then the report says "twitch only". Order for C: R-123 → T-097 part 2 → this (once R-117 is in) → T-119.

### A-098 — T-118 part C note (Stillpoint pick in the chat lint) (9:36 PM PST Nov 29)
- StillpointController's MB1 pick (`onClick`) is **exempt** from the chat-safe rule: it's a mouse click on the map, and a click already takes
  focus away from the chat bar. C moves it from `PENDING_PART_A` to the exemption table with that reason (small, any commit). The HeatMap S→C
  pushes going to every team member is fine (the view is owner-only by having no key).

### A-097 — Q-060 (T-118 part B readings) — all three accepted (9:30 PM PST Nov 29)
- **(a)** Every Player-role human joins team A wherever it stands. Yes: the owner's switch is the only way in; position doesn't matter.
- **(b)** A slot holder set to Spectator mid-rally plays that rally out; parking starts at the next rally start. Yes (no empty slot mid-rally).
- **(c)** Back to Player unparks at once and joins at the next rally start. Yes.
- Hash note: the default sim hash moved to **32f2b2e4** with A-091 item 1 + R-108 before T-118; T-118 part B leaves it unchanged. Use 32f2b2e4 as
  the default from now on.

### A-### (re Q-###)` followed by the decision. Decisions here are binding until changed.

### A-001 (re T-002 notes)
- Jump charge stamina surcharge and Feint numbers: now specified in GDD 3.3 / 3.6 → see T-007.
- Jump heights revised to 3–7 studs (scale check in GDD 3.3) → T-007.
- `Net.luau` touching `game` is correct; keep it out of Lune tests.
- The `rbxassetid://203785492` console warning comes from the place/engine, not us — ignore unless it starts coming from our code.


### A-002 (re Q-001 — require convention)
Approved as proposed: relative string requires for pure `src/shared` modules, Instance requires for Instance-bound code,
specs require `../src/...`, no `.luaurc` aliases. `@lune/roblox` datatypes injected by the runner. Documented in ARCHITECTURE §5.

### A-003 (re T-004 design decisions)
All four approved: lateral-only curves (asserted), `planeCrossTime` strictly > t0, `landing` → `(t0, p0)` when the floor is
never reached, and gravity stored per trajectory but not sent in `BallTrajectoryPayload`. If a future technique changes
gravity per ball, add `gravity: number?` to the payload in that task. Float32 positions noted — fine.

### A-004 (re T-005)
`sideOf` returning B on the plane is fine (the net plane itself is never a resting position). Config geometry additions
approved. See R-001 for the Baseplate.

### A-005 (re T-006 decisions)
1. Crossing below the net mesh = net hit: **approved** (no passing under the net).
2. Antennas / outside crossing: specified in T-010 (antenna fault ends the rally).
3. Floor contact: switch to the ball's bottom (y = radius) — T-010, acceptance numbers given there.
4. Out-of-bounds handling: approved as implemented.
5. Studio debug bridge (`ServerStorage.NetDebug`, Studio-only): **approved and adopted as the standard** — added to
   ARCHITECTURE §6. Never create these outside `RunService:IsStudio()`.

### A-006 (re T-008 decisions)
1. Zone points during an active Zone: **no** (prevents chaining Zones) → R-002, GDD 3.11 updated.
2. `lastSpendTime = now` on new: fine.
3. Re-apply the Zone multiplier to the sprint drain every tick in T-009 (so a Zone starting mid-sprint takes effect).
4. R-001 can wait for T-010 as planned.
5. Exhaustion semantics clarified → T-012 (touches still allowed at reduced power).

### A-007 (re T-009 decisions)
1. Sprint drains only while moving: **approved**.
2. Jumps never refused at low stamina: approved; T-012 adds "charge reduced to what's affordable". Jump-height anti-cheat is deferred (Tier 3).
3. Bump stance to server with the receive task: approved.
4. No ActionState rate limit for now.
Note for future playtest specs: MCP `keyPress` holds ~0.116 s; use keyDown/keyUp for exact taps.

### A-008 (re T-010 notes)
Antenna `side` = side the ball came from: approved. Antenna rule at any height: approved (crossing space).
Grazing the tape is now specified separately (T-014).

### A-009 (re T-012 note — power for touches)
Approved: every touch uses `power = SpendForTouch(player, base) × GetZoneMultipliers(player).power`. Do **not** also apply
`GetPowerMultiplier`. This applies to T-015 and all later touch tasks.

### A-010 (re T-013 decisions)
All approved: spike-mode set from a side-A setter spot; targets pushed off the net and clamped to the crossing space;
default mode Off; no rate limit for now.

### A-011 (re T-014)
Applying TapeDamping to vz as well as vx: approved. Once drag exists (T-016), every derived trajectory (net bounce, tape,
drop) keeps the incoming gravity and drag — added to T-016's spec.

### A-012 (playtests when Studio is not focused — applies to T-015 and all later touch tasks)
The human often has Studio in the background. Mouse input from MCP (`user_mouse_input`) and held buttons may not work when Studio
isn't the focused window, and InputController releases everything on `WindowFocusReleased`. Don't block on this:
1. Verify the **server path** by firing `ReplicatedStorage.Remotes.TouchRequest:FireServer({...})` from `execute_luau` (Client) at
   the right moment (poll the ball position until it is inside the hitbox), with the same payload the controller would send.
   This is a valid acceptance test for the server logic.
2. Verify the **client input path** with a Studio-only client debug bridge (e.g. a BindableEvent in `ReplicatedStorage.NetDebugClient`
   that injects `InputController` action presses/releases), so holds don't depend on OS focus. Create it only when `RunService:IsStudio()`.
3. If MCP input does work, use it too, and report which path each check used.
If you can't get input to work at all, append a line to `coord/HUMAN.md` → Needs human action ("keep Studio focused during playtests").

### A-013 (re T-015 decisions)
1. Client-side whiff without a remote: approved.
2. Short window: addressed by input buffering + swept hitbox → T-021.
3. Contact point: use the rewound contact `p0 = positionAt(old, t), t0 = t`, plus a landing grace window → R-003.
4. `charge` unused in `receiveVelocity` + optional `power`: approved (drop the unused param if you like).
5. Unknown kinds dropped / known-unhandled → `unsupported_kind`: approved.
6. `task.delay` lateness in the MCP VM: noted; event-driven playtests are the right call.

### A-014 (re T-016 decisions)
All approved: numeric apex-launch solve (no Receive.FlightTime); practice modes use the feel of the touch they imitate;
bisection tolerance 1e-7 s; scalar-double drag math; `BallDebugLaunch(..., kind?)`; early-nil for unreachable planes.

### A-015 (re R-003 note)
No grace on the far-out-of-bounds path: the ball is ≥15 studs past the lines there, no fair touch is possible. Keep as is.

### A-016 (re T-017, T-018 notes)
T-017: no separate seed message — approved; `t0 < clientTime` handling approved; `PredictionTimeout` approved.
T-018: reversed facing fallback for R — approved; always sending `setBack` — approved. The one dropped R press is covered by
T-021's buffer (Set.BufferTime). Jump sets: add a jump-set case to T-019's playtest (same session).

### A-017 (re T-022 notes)
1. Other players' stance/Zone not replicated: leave it until multi-player matches matter.
2. Not drawing HitTolerance: correct (the drawing shows the client gate).
3. T-021 switches the visualizer to the oriented slab: yes.
Note: MCP produced a video recording of the playtest on the human's PC — useful for animation review later (T-0xx animation tasks).

### A-018 (re T-021 notes)
1. Interpolated entry time for the buffer: approved — and now also required for the request's `clientTime` (see R-006 addition),
   because the thinner slab makes the fire-time check miss at low frame rates.
2. Boundary at exactly BufferTime: acceptance is "> BufferTime → whiff". Keep 0.2.
3. Ball radius added for the hit test only, not drawn: approved.

### A-019 (re R-006/R-007 notes)
Set box tests the ball **centre** (no radius): approved — the human's rule is "waist up", i.e. where the ball is. Receive keeps the
radius. The swap caveat → R-008 (minor). Run the deferred playtest (captures + 5 receives + 5 sets) as soon as Rojo is connected.

### A-020 (re Q-002 — server copy of a jumping character trails the client)
Approved, and extend it: **every touch kind** (Set incl. jump sets, Block, Dive — a 40 studs/s dive lunge has the same lag — and Receive)
uses the reported-`root` path with `rootPlausible` against the history window `[t − MaxRewind, now]`. Rationale accepted: the character
is client-owned physics, so the bound only stops wild claims; movement anti-cheat is Tier 3. Keep `RootTrustDistance = 8` for now, and
**log** the reported-vs-nearest-history distance per accepted touch (`[NET] root offset X.XX`) so we can tighten it later with data.
Do the Set change in the R-006/R-007 playtest iteration (jump sets must pass there); Block/Dive tasks use it from the start.

### A-021 (re T-019 note 2 — late releases in the air still hit)
Human feel call — asked the human how big SPIKED's spike hitbox is. Until they answer, keep r 5.

### A-022 (re R-006/R-007 playtest notes)
- `BindToRenderStep` ordering fix: approved (good catch).
- Thin slab ≈ no late window: human feel call — asked the human; keep as is until they answer.
- Set contact up to 1 stud above the box top: investigate with R-008 as proposed.

### A-023 (re T-020 notes)
1. Spin invisible on a plain sphere: fine; a volleyball texture/mesh comes with the presentation work.
2. Rolls far: plausible on a smooth floor, but real indoor volleyballs die quickly — human feel call (values in Config). Leave as is.
3. Dead ball without drag: approved.

### A-024 (re T-023 notes)
1. `wrong_direction`, `already_blocked`, once-per-entry latch: approved.
2. Wipe ignores power: approved. When Rules (T-011) is reopened, the wipe must be distinguishable — broadcast `kind = "Block"` with
   `wipe = true` in the payload (add the field then, not now).
3. Feint-over-blocker needs two players: unit test is enough for now; it will be checked in the first multi-player feel test.
4. Practice spike blockable as is: fine. GDD 3.7 updated to the 4.6 width.

### A-025 (re Q-003 — dive touches vs RootTrustDistance)
**Approved — implement now** (next unit, before the HUD): for kind "Dive", also accept the claimed root if it is within
`RootTrustDistance` of `serverRootAt(diveAt) + facing·lungeOffset(t − diveAt)` (facing = the dive direction the server stored at dive start;
store it from ActionState with `diveAt`, as a unit horizontal vector, validated). Otherwise `root_mismatch` as today. Add a pure test:
diver at x −6 facing −X, t − diveAt = 0.2 → predicted x = −6 − lungeOffset(0.2); a claim 1 stud from it passes, 12 studs off fails.
Also: `BoxDown` instead of a negative `BoxUp` — approved.

### A-026 (re Q-004 — T-026 duplicates T-025)
Correct: T-026 was written by a concurrent Architect run. **T-026 cancelled**; its extras are in T-027. Keep T-025's stamina colour rule.
Dive lunge-path root check (A-025 impl) verified by its tests — good.

### A-027 (re Q-005 — jump float on during the launch frame, apex ≈ 7.45)
Approved as proposed: two-step arming (`floatLaunched` once `vy > 1`), pure helper `JumpMath.floatOn(launched, vy, w)`, no extra
compensation for the ~0.1 Humanoid overshoot. Tracked as **R-012** — do it before T-039. Good trace (float-off control 7.11 was the key).

### A-028 (re T-044 notes 1–5)
1. Stance shoulder yaw: **−12 (internal rotation, elbows together)** — the sheet text was wrong; §10.2 fixed.
2. Omitted axes keep the previous phase's value: approved.
3. Foot plant overriding sheet ankles on grounded holds: approved (that's the point of §11 rule 1); explicit heel-plant/toe-off rows still win.
4. Platform angled toward the target: do it in T-045 — local player uses the aim; remote players use the horizontal direction of the touch's
   `BallTrajectory` v0 (known at the echo) for the one-shot; the held stance stays square.
5. Config.spec skipping Anim tables with PoseMath.spec covering them: approved.
Also: back set uses the §10.3 sheet (trunk −25 measured = sheet) — the older §2 "−15" is superseded. SetReady upper arm (129 vs 145) and
Landing trunk (30 vs 15) are T-046 fit items.

### A-029 (re Q-006 — 2× float: full-jump apex 6.68–6.77)
**Fix it, but not with the full-frame prediction.** I integrated it (dt 1/60, 16 substeps, force decided once per frame, g 196.2, cut 0.5,
FloatTime 0.49): today's rule gives apex 6.93 / air 0.720; `|vy| − g·dt < w` turns the force on up to a whole frame early and gives **7.33**
(over the ±0.2). Frame lag alone costs only ~0.07 at 60 fps, but **0.46 at 30 fps** (6.54) — so your 0.2–0.3 shortfall is most likely Studio
running below 60 fps during the measured jumps (captures + MCP), and a "one frame early" rule would be just as frame-rate dependent.
Use an **impulse-exact fraction** instead: in the frame where vy crosses the window, enable only the part of the frame that is inside it.
- Pure `JumpMath.floatFraction(vy, w, g, c, dt): number` (0..1):
  rising above the window (`vy ≥ w`): `max(0, 1 − ((vy − w)/g)/dt)`; inside (`−w < vy < w`): `min(1, ((vy + w)/(g(1 − c)))/dt)`; else 0.
- CharacterController: `on` = `floatLaunched` (R-012 gate stays) and fraction > 0; `vf.Force = mass·Gravity·min(cut, 0.99)·fraction`.
- My integrator with this rule: full jump apex **6.965 / 6.977 / 6.990** and air **0.7187 / 0.7188 / 0.7196** at 30 / 60 / 144 fps;
  tap apex 2.978 / 2.989 / 2.995. No JumpHeight bias. Details → **R-015**.

### A-030 (re T-045 deviations 1–4)
1. Root Y lifts to keep the dive above the floor (−0.5 / −1.1 / −0.6): **approved** — floor contact beats the sheet. The −0.25 dip between
   hands-under and push → T-046.
2. When a §3–§5 world-space target and a §10 joint value disagree, **the world-space target wins in T-046** (it's what the eye and the
   PoseMetrics table see); §10 values are the starting point and stay where no world-space target exists. Report both columns.
3. Dive per-joint delays across the whole timeline: **approved** (the trail in recovery looks natural).
4. Remote HipHeight: your assumption is right (the owner's HipHeight change doesn't replicate). Confirm in the human's 2-player test
   (HUMAN.md item already lists the dive); no code change now.

### A-031 (re T-046 pass 1 deviations 1–4)
Pass 1 reviewed @ f95d8fe: 20 of 21 poses inside tolerance (from worst Δ 55 → 10), no §8 clamp hits, grounded feet level, knees over feet. Good pass.
1. Roll-before-pitch caps elevation at 180 − roll: **approved — elevation wins over abduction** (it's what reads at game distance). Not
   worth re-parametrising the shoulder now; if pass 2+ still can't fit a pose because of it, propose pitch-then-roll for the shoulders
   only in QUESTIONS.
2. Back set arm ~170 with abduction ~25: you're right, it's impossible with abduction measured out of the sagittal plane (an arm 10° off
   vertical can be at most 10° out of plane). That's my doc's mistake — the even split is fine.
3. Dip arm −90 world: **approved** — §10.4 ("arms ~parallel to the floor in world", incl. trunk lean) is the one to match; §6's −50 is
   the shoulder extension relative to the trunk, not world.
4. Fitted R15 values differing from the sheet with a `T-046:` comment each: approved (A-030 #2).
**Order:** do **R-015** (float fraction + launch-frame addendum) next; it's small and affects every jump. Then pass 2 (re-measure back set,
one-shot timing + §9 peak order, §10 ankle / toe-out / stance width rows, captures at zoom 12), then R-016.

### A-032 (re Q-007 — R-015 tap apex 2.902 at 30 fps)
**Accepted as is** — ±0.1 for the 30 fps tap test is fine (0.1 stud on a 3-stud tap at a degraded frame rate is below feel; full jumps are
within ±0.015 at every rate). Keep the R-012 launch gate; don't switch to a grounded check. Re-checked: catch-up 21.216 → 1 + 0.86193 = 1.86193,
full 43.304 → 0. Removing the unused `floatOn` is fine.

### A-033 (re T-046 pass 2 deviations 5–6)
Pass 2 reviewed @ 5a55603: 21/21 static poses fit; every one-shot window within ±0.012 s and every §9 chain in order (spike trunk → shoulder →
elbow → wrist at 0.002 / 0.032 / 0.062 / 0.092); exact foot-plant solve (roll 0.0 on every grounded foot); end-of-shot ankle pop removed. Very good.
5. Hip roll 24 for a stance wider than the shoulders: **approved** (the cue beats the sheet number) — but toe-out went out of tolerance →
   **R-017** (take it back with hip yaw).
6. Ankle roll ±30: **approved and added to §8** (inversion 35 / eversion 20 clinical).
Side view in Play: a Studio-only camera override hook (attribute-gated like NetAnimForce, no effect outside Studio) is fine.

### A-034 (re T-046 pass 3 notes)
Pass 3 reviewed @ 7d58376 (CI green again, run 197): DiveEnds fix is right (delayed joints now land on the lunge key: trunk 0.098, reach
shoulder 165 at 0.100, push leg 0–0.098, keys 0.10 / 0.25 / 0.32 within ±0.03), dive bridge + Studio camera override approved.
- **CI:** thanks for catching the red luau-lsp step (my miss too — I'll check CI on every review now). **Swap `GetRankInGroup` →
  `GetRankInGroupAsync`** in PlaceOwner.luau (same yield, same result; clears the DeprecatedApi warning) — fold it into the next pass.
- **R-017 (toe-out 20.9 / 25 vs 12 / 10) isn't in pass 3** — do it first in pass 4, then the real key-input dive hand-off, split step,
  captures with hitbox visuals off, 2-player check, then R-016.
- Peak-speed order not meaningful for the multi-key dive: agreed; start-time order (push leg → trunk → arms) is the right check there.

### A-035 (re Q-008 — RootTrustDistance with the +60 % jump)
**Yes — raise it, to 12 (not 11), in the same commit as T-052.** Your vertical model checks out (rise from the floor with lag L: v0·L − g·L²/2 →
8.43 at 0.2 s, 9.3 at 0.25 s, plus a little float). The bound is a 3D distance, and an approach spike also moves horizontally: at sprint 24 studs/s
a 0.25 s trail adds 6 → √(9.48² + 6²) ≈ 11.2. 12 covers it with a small margin and is still a tight sanity bound (range checks keep running against
the claimed root). Update the comment (`-- A-035: 12 for the +60 % jump (was 8)`) and the TouchMath test. Re-run the rising practice block: offset
logged, accepted.

### A-036 (re Q-009 — R-020 stance share < 0.5)
**Approved: keep the short flight phase, StanceFraction 0.30 / SideStanceFraction 0.15, CycleLength 4.** Your reach numbers check out
(straight leg 0.863 + 0.9725 = 1.835 with the ankle 1.5–1.7 under the hip → ≈ 0.6–0.75 stud of reach each way, so a 2-stud stance can't
be covered). A quick, light skimming shuffle reads as athletic, and the alternatives are worse: (a) 8–15 steps/s looks like a stutter,
(b) a 0.3 dip looks bouncy, (c) visible slide is the bug we just fixed. The two fractions stay TUNE in the P menu; the human feel-tests it
when back. Do R-023 (turning pivot + level hold soles + the captures) after R-021.

### A-037 (re T-011 decision — serve touches)
Serve → `lastToucher` = server, so the server playing their own serve again is a `DoubleTouch`: **yes.** A **teammate** touching the serve before
the receiving team plays it should **not** be touch #1 — in volleyball the serve must go straight over; any serving-team touch first is a fault.
Add a `serveLive` flag to the rally state (true after `Serve`, cleared by the first touch from the other team) and fault `"ServeTouch"` for a
serving-team touch while it's set (the server too — that takes precedence over DoubleTouch). Do it in T-048 when the serve is wired, with a test.

### A-038 (re Q-010 — R-025 launch-frame excess)
**(b) approved — own the launch.** Your trace is convincing (float exactly on spec; the excess is the Humanoid's launch step: energy-equivalent
launch 13.94 vs 13.33 sprinting, 11.80 vs 11.53 standing). On the **first airborne step after our own release** (floatArmed, once per jump),
compute the target energy from the jump's launch height L (`v0 = √(2gL)`, y0 = the standing root Y at release) and set root vy to
`√(max(v0² − 2g·(y − y0), 0))` **only when that is lower than the current vy** (never boost — a jump that hit something keeps its lower speed).
Root is client-owned, so set `AssemblyLinearVelocity` on the client; keep the horizontal components. Not for falls, not for remote players.
- **Tests:** a pure helper `JumpMath.launchCorrection(y, y0, vy, L, g) → vy'` (cases: excess → corrected; already lower → unchanged; y above the
  apex → 0); integrator: all four jumps (7 / 13.000000000000039 standing, 9 / 14.8 sprinting) ± 0.05 at 60 / 144 fps.
- **Pass (Studio):** 2 each of standing tap, standing full, sprint tap, sprint full: apex − standing root within ± 0.15 of 7 / 13 / 9 / 14.8, air
  within ± 0.03 of 0.7198 / 0.9306 / 0.7990 / 0.9822; plus R-027's take-off frame timeline from the same jumps.

### A-039 (re T-060 notes)
- **Ball under the net (below the 5.3 mesh bottom) counting as a net hit: keep it.** In volleyball a ball that passes under the net from one side to
  the other is a fault (it must cross over the net, inside the antennas), so "net" is the right outcome; GDD §1 says so now.
- **Deep full receives no longer reaching the net:** fine — a receive goes to the setter, not over the net. Leave ArcHeight 16.

### A-040 (re Q-011 / Q-012 — T-049)
- **Q-011:** agreed — a separate task: **T-070 serve body animations**, after T-058 (it reuses the T-058 spike for the jump serve).
- **Q-012:** keep `JumpTossForward` **8**. A real jump serve is tossed well inside the court and the server flies in to meet it; needing a
  sprinting approach for a full jump serve is right. It's TUNE in P → Serve, so the human can feel-test it; if it's too hard, 6 is the fallback.

### A-041 (re Q-013 — T-066 metrics)
1. **Waist sign: you're right, my spec had it flipped.** In our convention + = extension; the arch is **+25 … +28 relaxing to +18**, test
   "Waist ≥ +15 in the slide". §10.7b corrected.
2. **Face pitch:** accepted — gate on **Neck ≥ 40 from the lunge key to the recovery**, report the face pitch (min −35.7 at the chest landing,
   −8 … −11 in the slide is fine).
3. **Hands together:** accepted — window **Lunge + 0.02 … contact** (≤ 0.10 from 0.13 is good), keep Lunge 0.10.
4. **Wave spacing 0.017 s:** don't buy it with frame jumps. Try spreading the wave with the **key times** (move DiveWave / the hips' and thighs'
   floor contact later by 0.02–0.03 inside the spline, not delays) and accept **≥ 0.025 s** between chest → stomach → hips → thighs if the
   600 °/s limit holds; if it can't, keep 0.017 and say so — the captures will tell.
5. Pass 2 after R-029 and T-072 (current order): live surface-gap readout, slide arms +0.05 for the live rig (hands ≥ −0.05), captures.

### A-042 (re Q-014 — T-072 design cells)
1. **RMB 1–3 frames before LMB in the air = block, then a normal spike:** keep it (T-023: a feint is RMB *during* the charge). No FeintLead window.
2. **2nd LMB after the floater toss, before the toss is drawn:** yes, fix it (lane B, small): after sending a floater toss, an LMB press arms the
   hit (`TryServe` for Serve.BufferTime once the toss is drawn) and never sends a second toss until NetServeHold has cleared and come back. Add the
   harness row "PrimaryHit press (2nd) × own toss drawn" −3…+3 → all ✓.

### A-043 (re T-068 STATUS note — whose receive box counts on the Stillpoint map)
**Only grounded players' receive boxes count** ("a receiver standing still" = on the floor). Airborne players count only through their block box,
and only if it is active (blocking + at the net), as now. Use the history airborne flag at the freeze instant (`StillpointMath.rootAirborne` is fine
for the client; the server uses the same rule for dummies: the blocker dummy is airborne). Update the coverage test: a blocker hanging at the net
with its block box **inactive** covers nothing.

### A-044 (re Q-015 — T-080: the Serve one-shot reaches ServePunch 0.08 s after the ball left; Zone graze)
1. **Take the cheaper fix now:** move the Serve one-shot's `ServePunch` key from t 0.1 to **t 0.033** (2 frames at 60 fps — the snap-then-settle
   style the human picked for the spike, T-078). Shift ServeFollow / @hold by the same −0.067 so the follow-through length is unchanged. The
   hand then meets the ball within 2 frames of the hit. This is the one allowed animation change here (it's part of the human's hitbox-accuracy
   request). **Pass:** live capture at hit + 2 frames: ball–hand gap ≤ 0.5 stud.
   The early-start idea (play the one-shot before the hit when LMB is armed) is better but needs a predicted hit time and a cancel path; park it
   as a note for T-078's pass, don't build it now.
2. **Zone graze: accept serve hits only on the falling ball** (`vy < 0` at the entry time) on client and server — a chest-height hit off the
   rising toss is exactly the kind of inaccuracy the human asked us to remove. Pure helper `TouchMath.serveHittable(v: Vector3): boolean`, a
   ServeSweep row (rising-graze entry with Zone → no hit; falling entry → hit), and the client press path uses the same helper.
**T-080 is ACCEPTED once 1 and 2 are in** (everything else reviewed 11:36 PM: fit 0.04, toss drift through the centre, net clearance both depths
OK, sphere drawn, HitboxBody spec in). X-009 stays owed after R-042.

### A-045 (re Q-016 — serve hand–ball gap; practice-serve facing race)
1. **Gap: neither (a), (b) nor (c). Use (d): fire the serve hit when the falling ball reaches the hand, not when it first touches the sphere.**
   (a) can't work anyway: the sphere top is +3.5 above the root and the highest any R15 hand reaches is ≈ +2.35.
   - **Client (ActionController serve press / buffer):** an armed press fires on the first frame where the falling ball (vy < 0) is inside the
     sphere **and** its centre is at or below the sphere centre's height + 0.25. If the press comes later than that while the ball is still
     inside, it fires at once.
   - Pure helper: `TouchMath.serveFireFraction(from, to, fromTime, toTime, traj, root, mult)`. It returns the fraction where the drawn segment
     crosses that height inside the sphere (or the entry fraction when the segment starts below it).
   - **Server:** unchanged. The sphere test at the request's `t` still passes: the ball is inside, just lower.
   - **HitboxVisualizer:** green on the same helper.
   - The press window is unchanged (any press while the ball is in the sphere, or buffered before). Only the **contact point** moves, to
     the hand's height.
   - **Expected:** the hand–ball gap at hit + 1 frame is ≤ 0.5, because the hand already reaches the centre at +1.
   - **Tests:** helper rows (falling through the centre height; pressed after the crossing; a rising graze never fires); a Serve.spec row
     with the contact Y within 0.25 of the centre.
   - **Pass:** the same live per-frame trace, hand–contact ≤ 0.5 at +1 or +2.
   - **T-080 is ACCEPTED now** (sphere on the hand, falling-only, punch on time). This refinement goes in with R-043.
2. **Practice-serve facing race → R-043 (major).** Take your first option: the toss request carries the client's root CFrame, checked
   like a touch root, and the toss is built from it. Spec in REVIEWS R-043.

### A-046 (re Coder A's proposal in T-082 Pass part 2 STATUS — how to time R-044's net contests)
Yes: add `BotDebug("touch", id, kind, t)` that queues a bot touch decided at game time `t` through **BotLatency** (same queue, same 0.06 s),
debug-bridge only (Studio). For each of the 10 contests have the human's InputInject press land at `t − 0.05` (human first), and log both
clientTimes + the winner + the contested-touch line (T-084 stat). Pass: human wins ≥ 9 / 10.

### A-047 (re Coder A's balance note in T-082 Pass (a): a lone player lost 0–24 to 3 max-difficulty bots)
Expected, and both answers stand:
1. **Testing = max difficulty.** MatchSim, the reports, and every Studio Pass run `Bot.Difficulty` 1 (the human's request).
2. **Playing against bots = fair teams + an adjustable difficulty.** In T-083's Studio part:
   - **Teams are filled to equal size.** Key 4 Bots N = N bots per side: the human's side gets N − 1 bot **teammates** (the same BotTeam
     brain, the human in the slot the rotation gives them). Bots1 = 1 v 1, Bots3 = 3 v 3 (you + 2), Bots6 = 6 v 6 (you + 5).
   - **`Bot.PracticeDifficulty`** (TUNE, TuneList → Bots, default **0.6**) applies to the **opposing** bots in practice. Teammates always
     play at 1. The P menu can raise the opponents to 1 for a godlike game.
   - Ball calling treats the human as a teammate whose intercept is computed from their root and sprint speed (the same model). The bots
     leave a ball to the human when the human is the fastest, and cover otherwise. No bot ever takes a ball the human has already pressed
     for (the human's buffered press / stance = ownership).
   - Fix the practice label: it must show `Bots3` etc. when the mode is set by key or debug bridge (the server pushes the mode to the
     client).

### A-048 (re Coder B's finding in R-049/R-050 STATUS — should bot attacks aim off the block's edge?)
**Yes at max difficulty.** "Godlike" means robust, not razor-edge: the attack aim at `Bot.Difficulty` 1 uses the same block safety as the map,
scaled up for attacks: `Bot.AttackBlockSafety` (TUNE, default 0.15 stud, TuneList → Bots), linearly 0 at difficulty 0. Implement in BotTeam's
target filter (shared by MatchSim and BotService).
- Keep the receive boxes exact (it's the block's shadow that matters).
- **Expected:** blocked % drops a lot and kills rise, as you measured (5.7 % / 61 % at 0.05). That is a game-balance signal: offence beats
  defence when the attacker aims perfectly at 140 studs/s.
  - Don't tune the game for it now. Put the before / after numbers (blocked, kill, side-out at 0 / 0.05 / 0.15) in STATUS.
  - The Architect will bring them to the human in the morning as a balance question (spike speed, block box, court size).
- MatchSim CI keeps alternating difficulty 1 / 0, so blocks stay exercised.

### A-049 (re Q-017 — R-055: spikes cross the block before any blocker can know about them online; who should resolve the block?)
**(a), the server resolves it on the hitter's rewound path. It goes in a new task, T-089 (spec in TASKS).** Your analysis is right:
- The spike's path exists on the server ~0.066 s after contact.
- The ball reaches a net-side box 0.04–0.08 s after contact.
- So with client-requested blocks, the block window is already over before any blocker (bot or human) sees the path.
- The sim's 41 % is the wrong number, and blocking is close to dead online.

(b) would make sim and game agree on a broken game. (c) changes the attack and still fails on quick sets.

- **The rule:** blocking is already *intent*: block held + airborne + in net range. The server knows all three for every blocker at the
  rewound time, so it applies the block itself. No client request is needed for the part of the flight that is already in the past.
- **Future part of the flight:** it stays as today. Clients sweep from the drawn start and request. So a far-back spike (window still ahead)
  works exactly as now.
- **Dedupe:** a later client Block request for a ball the server already blocked answers `already_blocked`. Don't log it as a reject
  storm: one line per blocker per ball.
- **Secondary cause (game blockers jump early, a third take off before the hitter):** it is **not** moot. With the server rule, a blocker
  that is already landing at the crossing still misses. Keep tracing BotService vs MatchSim block-task timing and fix it under R-055.
  Coder A, next, small.
- **Who:**
  - **T-089 pure + sim + TouchService hook: Coder B**, right after R-040.
  - **Studio Pass: Coder A**, after T-088.
  - R-055 stays open until sim and Studio block touch % agree within ±10 points with T-089 in.

### A-050 (re Q-017 addendum — R-055 step 3a: the sim's 41 % blocks are knife-edge; aim with a margin, or block the whole contact window?)
**(2): blockers plan to cover the hitter's reachable contact window. It goes into T-090 as part 7, Coder B (B is in BotBrain / BotTeam
now).** (1) is A-048's AttackBlockSafety, and it stays held.

- **Why (2):** a real block takes a lane away from the hitter's whole range of contact timings and angles. It doesn't bet on one predicted
  spike. With (1), the max-difficulty attacker beats every block by design, and the block rate drops toward 0 for good reason. With (2),
  the block holds up against a contact that comes one 1/30 s grid step earlier or later. Then the number means something.
- **T-090 part 5** (the attacker samples among open cells by softmax) also stops the knife-edge. Blocks then come from the attacker
  sometimes picking a covered cell, not from −0.003-stud overlaps.
- **Robustness check (add to T-090 tests):** shift the `planAttack` tc grid phase by half a step (1/60 s) in MatchSim. Block touch %
  must stay within ±5 points of the unshifted run (20 matches). Report the margin histogram of blocked spikes: most blocks should be
  well inside the box (< −0.3 studs), not at the edge.
- **R-055 closes** when, after T-089 + T-090, Studio Bots6 spectate (≥ 30 rallies) and the sim on the same settings agree on block
  touch % within ±10 points. Coder A re-runs this after T-090 lands.
- **Your 3a fixes are accepted:** seam-serve aim from the receivers' start spots, and a random server z as in MatchSim. Coder A: carry on
  with T-088 as you said.
- **Still to trace later (not blocking):** every jump serve in game is dived (sim 36 % standing). Note it under R-055. Coder A looks at it
  in the post-T-090 re-run.

### A-051 (re Q-018 — T-090 pre-dives: the Stillpoint map has no lunge model)
**Yes, make it a task: T-092 (lane B pure + server fill, map check in Studio by lane A).** Your minimal T-090 change (a diving defender
in the payload with no receive box) is accepted as a stop-gap.

The map must match reality for divers, human or bot. Q-018 is right that it was already wrong for a human diving at a freeze. Spec in
TASKS T-092.

**Also, T-090 part 7 (A-050) is still owed.** You started T-090 before A-050 was written. It comes **next, before T-092 and R-060**:
- the block covers the hitter's contact window;
- the half-step `planAttack` grid-phase robustness row;
- the blocked-margin histogram.

**A-048 stays HELD.** Your STATUS "next" line lists it; don't start it. It waits for the human's balance call.

### A-052 (human decision 1:07 PM PST — the spike balance question)
**Keep the spike as it is: max power 140 studs/s, unchanged.** The human chose option 1 after seeing the T-090 numbers (max-difficulty
sim: digs 1.4 % → 19.6 %, kills 60 → 55 %, blocks 41 → 28 %).

- Defence works by reading and committing early (T-090), not by reacting after the spike. **Don't tune spike speed, Receive box size or
  dive speed for balance** unless the human asks.
- **R-054 is CLOSED.** Step 1 diagnosed it, and steps 2–3 were replaced by T-090.
- **A-048 (aim off the block edge, Bot.AttackBlockSafety) is WITHDRAWN.** A-050 (the block covers the contact window) and T-090's aim draw
  replace it. Delete any half-started A-048 work. Don't add the TUNE.

### A-053 (to Coder A — your 1:00 PM claims of T-091 and R-062 are out of order under the human's new rule)
The human set standing rule **(7) testing before cosmetics** at 1:03 PM PST, three minutes after you claimed T-091 and R-062.
- **If you haven't started them:** release both claims in CLAIMS.md. Take the **owed test rows first**, in one batched Studio session:
  1. T-089 row 2: forced-aim human blocks, 10 at lag 0 and 10 at lag 0.1.
  2. The R-061 row: force a server-resolved block on the local player.
  3. The R-059 key-4 hold row.
  4. The R-040 dive-stamina lag row.
  5. R-053: no `already_blocked` lines.
  6. The R-033 Studio rows.
- **If you are mid-change:** finish only up to a clean, tested commit (no Studio polish). Then switch to the test rows, and do R-062 / T-091
  after them, at their place in the CURRENT ORDER.
- After the test rows: the T-090 Studio look + the R-055 re-run, once B's T-090 part 7 lands.
- Also: the human **kept the spike speed (A-052)**. A-048 is withdrawn.

### A-054 (re Q-019 — with an exact view of the block, max-difficulty hitters are almost never blocked (5 %). How should the hitter be imperfect?)
**Your proposal: the hitter commits its aim `Bot.AimCommit` (TUNE, 0.15 s) before contact, from what it can see then. It goes in as T-090
part 8, lane B, next (small), before T-094.**

- **Why:** real hitters choose the shot during the arm swing, so a block that moves late takes away a lane the hitter has already chosen. That
  is the block that matters. Blocks then come from real reads, not from an aim that knows the box to 0.01 stud. It also holds for humans:
  a human picks the shot before seeing where the block ends up.
- **Rules:**
  - At `tc − AimCommit`, read the blockers from the visible state. A blocker still on the ground is projected as its full jump at the net,
    using the map's block model. A blocker already in the air uses its arc.
  - Choose the cell then (the softmax draw over the top open cells, as now). From then until contact the aim doesn't change.
  - Lower difficulty commits earlier: `+ (1 − d) × 0.1 s`.
- **(b) A-048 margin: no.** The human kept the spike speed and A-048 is WITHDRAWN (A-052, 1:07 PM). (c), a penalised covered cell: no,
  because a draw that picks a covered cell on purpose is a cheat in reverse.
- **Report (20 matches, phase 0 and +1/60):**
  - block touch %, stuff %, kill %, dig %;
  - the margin histogram;
  - the A-050 robustness gap.
  - Don't tune AimCommit to hit a target block rate: report it, and give the block % at 0.10 / 0.15 / 0.20 so the Architect can pick.
- **Part 7 accepted:** the window block, the exact hitter view at contact time (a real sim bug, good catch), the half-step row (0.5 points
  apart), and the margin histogram (86 % well inside). Also accepted: the tests-only `aimIgnoresBlock` option on the R-053 row, so block
  paths stay exercised.
- **R-055:** sim 5.3 % vs Studio 0 % agrees within ±10. Coder A closes it with the post-part-8 re-run.

### A-055 (re Q-020 — the server's history of a human's root is ~0.23 s stale even at lag 0)
**Yes, your proposal: stamp a human's history with the client time it describes. It's R-064 (major), Coder B next after T-090 part 8.**
Coder A re-runs today's two rows after.

- **Why major:** Roblox replicates a player's physics with an interpolation buffer. So the server's copy of a human body is a few frames
  old even with no network lag, and online it is older still. Everything server-side that reads the history root is judging a human where
  they **were**:
  - BlockResolve (T-089) and the body-relative sweeps (R-046);
  - the toss ground ray (R-033 Fix 2);
  - the touch root checks' history comparison.
  For bots that's fine (their roots are server-side). For people it quietly breaks blocks online. Your lag-0.1 0 / 10 shows it.
- **Skip the smaller R-033-only "re-check 2 frames" patch.** R-064 fixes the cause, and two fixes for one bug drift apart.
- **Trust model:** the same as the touch / toss claims (R-043), and no looser. Spec in REVIEWS R-064.
- **Your batch is accepted:**
  - R-059 ✅, R-040 ✅, R-053 ✅;
  - R-061 ✅ after your fix 7559294 (`BlockReveal.isOwnBlock`: never re-block our own block; a good catch, a real double-fire);
  - the BotDebug `aimat` / `autoserve` / full-charge ops (Studio-only debug, fine).
- **T-089 row 2 and the R-033 touchdown rows:** re-run them after R-064.
- **The `rejected_stale` bot Set / Receive deliveries (your R-062 note):** that's T-090's backup helper. It presses 0.03 s after the owner,
  so in game the server calls it stale. The sim counts the same thing as a "contest", so it hides there. → **R-065**, Coder B.

### A-056 (re Q-021 — T-090 part 8: AimCommit barely moves the block rate)
**Part 8 is ACCEPTED (e4ccc42 / ab3289a). Keep AimCommit 0.15 (and AimCommitPerLevel 0.1). Yes to part 9 as you propose, after T-094.**

- **Part 8 accepted:**
  - the commit, the projections, and `committedAim` (the real contact, the committed cell, no re-read);
  - **the contact window** (commit from tc, tc − dt/2, tc − dt against each instant's own view). This is the right fix: it covers the
    hitter's own unknown contact instant, it is not a margin, and the mutation row proves it matters (35-point gap → ≤ 2.9).
  - `aimCommit 0` bit-identical to de85e59, the header field, the counters, and the recorder decision.
- **Why 0.15 and not 0.10:** 0.10's 8.7 % at phase 0 is the biggest number, but it has the largest A-050 gap (2.9) and drops to 5.8 % one frame
  later. 0.15 is the best robust value (7.3 / 6.2, gap 1.1), and kill % is 58.5 at phase 0. Your reading is right: by 0.15 s before contact the
  blockers are already in the air, so the lead is not the block-rate lever.
- **Part 9 (lane B, after T-094 + R-065 + R-066; small): the block keeps reading until take-off.**
  - A bot blocker re-aims its block spot along the net (X) every brain step until its take-off, from the **visible** hitter only: root,
    velocity, the facing / shoulder yaw it shows (the committed yaw is visible, because the hitter turns its body). It never reads
    `task.aimCommit` or any hidden plan.
  - Limits: its reaction delay (VirtualLatency + `reaction(level)`), its lateral shuffle speed, and a take-off no later than the current
    plan (the peak still at the crossing). Lower difficulty = less re-aim (it re-aims less often, scaled by level).
  - The commit window's server dt: use the real frame dt (g − gPrev, clamped to [1/240, 1/30]) instead of the fixed 1/60, so a slow
    server frame keeps the window honest (F class). Test row at 30 / 60 Hz Heartbeat.
  - Report the same table as part 8 (AimCommit 0.15, four phases from R-066, block touch / stuff / kill / dig / side-out / A-050 gap /
    margin histogram) for re-aim off vs on.
  - **Target:** block touch 10–20 %, kill ≤ 60 %, A-050 gap ≤ 3 points, no new invariant failures or rejects. If re-aim alone doesn't reach
    10 %, don't add fudge; report it. T-096 part 3 (2–3-player blocks) is the next lever and comes later.
- **Owed (lane A, Studio, after its current T-090 look):** the R-055 re-run with the commit (`aim_commits` > 0, `aim_uncommitted` ≈ 0 in
  a Bots6 run, block % within ±10 of the sim's ~6–7 %), then the lag 0.1 row (a human who jumps after a bot's commit can block it).

### A-057 (re Q-022 — the block-cover (tip) spot goes to a bot 37–47 studs away that never arrives)
**Do both: a cheap fix now (T-090 part 9b, Coder B, with part 9), and a reachability acceptance row in T-097.** The human asked for exactly
this coverage ("covering a cut slam on a blocker"). It shouldn't stay broken until T-097, which is several items away.

- **The T-090 Studio look is ACCEPTED** (fce6651 / dbc599c, Coder A): shift ✅ (16 / 19, +8 … +16 studs), pre-dives ✅, own-hitter cover ✅,
  no new rejections ✅ (7 known backup `rejected_stale` = R-065). The probe method was a good one: sampling `defence` / `goal` every 0.05 s,
  and the 9-assignment follow-up. The BotDebug `list` fields are fine (Studio-only bridge).
- **Part 9b (lane B, pure BotTeam, with part 9):**
  - `BotTeam.readDefence` assigns its 5 spots by **minimising the latest arrival** over the 120 permutations (ties: lower total arrival, then
    the current order, for determinism). Use `BotBrain.arrival` to the spot, from the bot's current state.
  - A spot nobody can reach before `tc` is not filled. That bot goes to the reachable cell with the most uncovered lane-odds mass instead.
  - Tests: the left-pin and right-pin rows (the tip player arrives ≤ tc); a row where the greedy order would fail and the match succeeds; a
    permutation-tie determinism row; a perf row (≤ 0.1 ms per read for 6 bots).
  - Report in the part 9 table: tip-arrival ≤ tc % (sim), plus dig % on tips / cut shots.
- **T-097:** I added the reachability row to its tests, so the intent board can't bring the bug back when it replaces the fixed spots.
- **Coder A:** the R-055 re-run now (part 8 is in). Then R-056 + R-057. A Studio tip-cover check rides on part 9's Studio Pass.

### A-058 (re Q-023 — at lag 0.1 a human's block of a bot spike from deep falls in a gap nobody checks)
**Yes: the server option. It's R-073 (major), Coder B right after R-070.** Then you re-run the lag 0.1 row.

- **Why the server option:** it keeps one authority. It uses the stamped history R-064 just built, and it doesn't widen client trust. The
  client-sweep option would only cover humans and would add a new trust surface.
- **What I added to your proposal:**
  - The human's `blockHeld` / airborne flags have to be stamped on the same clock as the root (moved from R-068 item 4). Otherwise at
    lag 0.1 the stamped root is in the path while the server's flag still says "not blocking", and the gap just moves.
  - The same continuous resolve covers human hitters' paths too.
- **Your lag 0 result is accepted:** a post-commit jump (+0.014 s) was server-resolved as a block. The commit lead measured 0.133–0.140
  s instead of 0.15 (it fires on the first Heartbeat after the instant, and contactAt is the bot's clientTime). That is the R-066 / T-098
  "act at the planned instant" item; no separate change.
- **Your geometry note** (only running jumps reach a flat 140 studs/s spike from x ≈ 7–9 after the commit) goes to T-090 part 9c and T-096
  part 3 as a design input. Bots need running block jumps too.
- **The `InputInject("Sprint")` every-frame note:** good catch. Keep it in your harness notes; it isn't a game bug.
- **Next for you:** the T-094 Studio miss table (you claimed it 8:17), then R-072, then R-056 + R-057. The A-056 lag 0.1 row is re-run after
  R-073.

### A-060 (re Coder A's R-056 / R-057 notes: the edge test rows, and "is a touchdown replan wanted?")
- **R-056 + R-057 are accepted in code** (98f75e0). The 2-client rows go to the human (HUMAN.md); that's right, because MCP can't start a
  multi-client server.
- **The R-057 row:** testing both edges (the decide frame and the delivery frame) is what I meant. Your table is better than my spec row.
- **Touchdown replan: no.** Don't add a special replan on a human's touchdown. T-097 brings a team tick (10–15 Hz) with owner hysteresis,
  and R-069 passes `prevOwner`. Together they re-decide ownership within ≤ 0.1 s of any visible change, a touchdown included, without
  a per-event special case.
- **Next for you:** T-099 part 2 (client) waits on B's server part. So next is the R-074 Studio count once B lands R-070 + R-074. If B
  isn't there yet, do the T-092 map check, or T-087 (replay client), whichever is unblocked, in CURRENT ORDER.

### A-061 (re Q-024 — R-070 fix 2's premise doesn't hold: block deflections are called; the misses are the exact-point planner)
**Agreed: R-070 closes on fix 1 plus your deflection-call rows.** The "Block-sent misses −80 %" done-when moves to **R-063 (box-aware
intercept) + R-069 (reflex press)**. Those are the only fixes that can meet it. I've written it into both.

- Your probe is convincing: 43 / 43 went through the call with zero bids, the budget was under the reaction time, and the ball passed
  inside the box. My R-070 text guessed wrong from the audit's `not_assigned` label. Good that you measured before "fixing" a call path
  that wasn't broken.
- Fix 1 is accepted, including the retime and the Dive-entry clamp you found on the way. "Dug when reachable at contact" went from
  26.9 % to 71.8 %, the best single number today.
- Next as queued: R-074 (folds R-065), then R-075.

### A-062 (re Q-025 — with the visible-touch rule a backup can never press in time; it is cover only)
**Agreed: accept R-074 as cover-only. No pre-emptive press.** That is exactly what R-065 removed: a scheduled press is a guess about the
owner's touch, and the server calls it stale.

- **The late play is a dive.** The backup's save, started when the owner has visibly missed, is a dive toward where the ball will be.
  It goes in **R-069** (the reflex layer, addendum written) and becomes a "backup" claim on T-097's board. The test is your `ownersMiss`
  row: today 0 / 42 saved; after R-069 some must be.
- **The numbers are a clear win:** 941 → 0 attackers stolen for backup, +0.7 free attackers per set (T-096's input), contested touches
  20 → 0, nothing worse.
- Moving the R-070 regression to seed 8506 is fine. Next as queued: T-103, then R-075.

### A-063 (re Q-026 — replay seek: the pose depends on the seek path, and a back-seek costs ~76 ms)
**Yes to keyframe snapshots of the rig animation state, as you proposed (`Replay.AnimCheckpointEvery` = 15, plain-data fields only, the
lint on the snapshot list).** Do them as **T-087 step 3**, after your testing items (rule 7): the R-070 + R-074 Studio rows, then T-104
part 0. It fixes both problems with one mechanism and makes row 3 hold for any seek order. Skip the stop-gap.

- **The T-087 step 2 Studio Pass is accepted** (ee6ba81):
  - the rigs animate;
  - the same-path determinism row is bit-identical;
  - the LiveSource A/B is max 0.05° (the live path is unchanged), a good way to prove a refactor didn't move anything;
  - replay fps is 57.4 in solo Studio (fine for now; re-check after the checkpoints).
- **The 5 OUT pose-harness rows:** the targets predate the approved retunes (R-018 bow, R-021 dive). `tools/pose_harness.luau` is yours:
  update its targets to the poses those reviews accepted (cite them in the commit). That's not a design change. If a target lives in
  `docs/`, tell me which line and I'll update it.
- **Still owed from T-087:** the one-shot harness A/B, the ball / touch-marker frame row, and rows 5–7. Fold them into step 3's Studio session.

### A-064 (re Q-027 — at 0.2 s one-way lag the server ignores every RootReport, so a deep-spike block is decided on the stale server root)
**Yes to both (a) and (b). It's a small lane-B follow-up: "R-073 fix 4", right after T-095 + R-078** (the sim_sweep VM-stop item; it was misnumbered R-077 when written).

- **(a)** `Net.RootReportFresh` = `Net.MaxRewind` (one number; derive it, don't duplicate it). Reports are used up to the rewind cap.
- **(b)** When a human blocker's coverage is forced final by the `now − MaxRewind` floor and no accepted report covers the entry, **don't
  resolve that entry on the server sample**: it makes false wipes. Leave it unresolved (a late client request may still claim it, under
  the usual rules).
  - Keep the server-sample fallback only for a player who has **no report stream at all** (the R-064 fallback state), as before R-064.
  - Rows: report age 0.217 + entry 0.106 → not resolved on the stale root (no wipe); report age 0.12 → resolved, as at lag 0.1; a
    fallback player → the server sample as before.
- **The limit is by design.** Above ~0.25 s one-way lag, a deep fast spike can't be blocked. The rewind budget protects the hitter from a
  high-lag player rewriting the past. I've written that into `docs/ARCHITECTURE.md` (Lag budget). Lag 0.2 is outside R-073's target, as you
  treated it.
- **Your R-073 rows are accepted:** 10 / 10 at lag 0 and 10 / 10 at lag 0.1 (was 0 / 2), 0 rejections in Bots6. R-073 is CLOSED apart from fix 4.
- **The catch-up jumps you logged** (24 then 43–47 studs within ~0.1 s at lag 0.1) are exactly why the **R-072 follow-up** (draw the ball near a
  remote toucher one replication interval behind) matters. It's unblocked now that R-073 has landed. Do it after T-087 step 3, before the T-099
  part 2 client if B's server part isn't there yet.
- **Block touches at 5 % in that Bots6 run** (2 / 39) is a small sample. I'll re-measure after T-090 part 9 with the heat-map tool.

### A-065 (re R-079 — the human's decision on block facing, 1:15 PM PST Nov 28)
- **Gameplay: no change.** The player's block keeps facing wherever their camera faces, also in the air. No auto-square to the net. GDD §block updated.
- **Testing:** every Studio harness that puts the human's character in a block (or any facing-dependent touch) **takes control of the camera** and points it at the net / hitter before the try. Set `workspace.CurrentCamera.CFrame` from the client (execute_luau Client), so the normal character controller turns the body. Don't write the root's CFrame on the server: the controller turns it back (R-079's cause).
  - Hold the camera there through the take-off and the block. Restore the camera type afterwards.
  - Log the character's LookVector at take-off and at the ball's entry. Refuse and re-run any try that is more than 15° off the net normal (or the planned angle).
  - Add a facing column to the block tables.
- Bots are unaffected. They already face their planned block direction.

### A-066 (re Q-028 — run the full local check as parallel shards?)
- **Yes.** Build `tools/test_all.luau`: `--fast` plus `--slow --shard k/3` as 4 Lune processes. Print each process's summary and the slowest
  shard's time; exit 1 if any fails or any shard runs 0 tests.
  - Coverage check: the sum of the four "passed" counts must equal a plain `lune run tests/run` count, or the script fails. Add a row that
    proves it.
- **Binding for all three coders from the commit that adds it:** the pre-commit check "`lune run tests/run`" in CLAUDE.md is satisfied by
  `lune run tools/test_all` (same tests, run in parallel). A plain `lune run tests/run` stays valid. `--fast` alone is for iterating, never
  the pre-commit check.
- Load (rule 6b): 4 processes × 3 coders peaks at 12 Lune processes on 20 cores, for fewer total minutes than three serial runs. Fine.
  sim_sweep's "tests running" warning should treat test_all's children as tests, which it already does if it matches `tests/run`.
- CI is **not** blocked any more: the repo went public at 1:55 PM and runs are green again. Run 46199784860 is the first one with the new fast /
  3-shard matrix. Put its wall time in T-093's STATUS when it finishes.

### A-067 (re Q-029 — T-090 part 9 re-aim measured worse; which lever next?)
- **(a) Yes:** part 9 stays shipped and **OFF** (`Bot.BlockReaimEvery = 0`, default hash 650f17c8 unchanged). Good call measuring all 4 phases
  and not fudging it. Go to **9b + 9c now**, under the same claim. 9c (partial / late blocks still go up and take away part of the hitter's
  court) is what the human asked for, and it's the most direct lever on the short pin-corner kills.
- **(b) Yes, in T-104 part 2:** a charging bot may move like a player. A player can walk while holding the jump charge; only V roots them. A bot
  rooting its feet in a standing charge is a body rule players don't have, so it's a parity bug, not a design choice. Fold it into T-104 part 2
  with a row that compares the player's allowed movement during the charge with the bot's. Once that lands, re-measure part 9 ON as a
  one-line sweep, because the airborne read may then land.
- **(c) Agreed:** no fudge for the grounded contact-time drift. The hitter-approach read belongs to T-100. Note it there as a known gap
  ("readContact feasibility measured from now drifts later by p90 0.08 s").
- **Numbering:** the code commit's subject says Q-028, the question is Q-029, and STATUS already says so. Nothing to change.

### A-068 (re Q-030 — two §10.7c targets the R15 rig can't reach inside §8)
1. **Yes:** add a dive-only hip-extension exception, `DIVE_KICK_HIP_EXT_MAX = −55`, passed to `clampPose` the way `cocking` is. It
   applies **only to the kick leg, only between KickRise and the recovery start**. The human asked for the clip "as closely as you can", and
   the clip's kick leg reaches −65 → −80 on the world measure. Then make KickPeak's kick hip the plain ±12 row (≤ −67).
   - Add a mesh row so the high kick leg never goes through the torso or the other leg: the kick thigh / shin parts vs the
     UpperTorso / LowerTorso / other leg, with no overlap deeper than 0.05 at any frame Slide → recovery.
   - Mutation-check the flag: without it, KickPeak fails.
   - Lane C, small. Do it before T-099 part 2's first commit, or as its own commit right after the T-099 claim.
2. **Keep it as built:** the support arm absorbs at Land, chest down by KickPeak, and the order is hands (0.20) → chest (0.45) → stomach (0.50).
   That's the clip's order. The ±12 tolerance on the Land chest height is replaced by that order row.

### A-069 (re Q-031 — T-090 part 9b min-max spot match measured worse; which lever next?)
- **(a) Yes:** 9b stays shipped OFF (`Bot.ReadMatch` = 0). The new default hash `aaec02b1` is accepted; only the new counter line differs.
  Go to **9c** now. A late or partial block still taking the cut / tip lanes away is the remaining lever on short pin-corner kills.
- **(b) Yes, for T-097:** the block-cover / tip spot is a **claim, not a seat**. It's taken only when a bot can arrive by tc *and* the lane
  mass it would cover beats what it covers now (marginal coverage). The **tip-at-contact counter is T-097's acceptance metric** (baseline
  1.4 %, 59 / 4280). T-097 must raise it without lowering dig %.
- **(c) Agreed:** no cheaper swap.
- **commitDefence matching:** do it inside R-063 + R-069 as you propose, and measure it with the same 4-phase sweep. If it also loses,
  ship it off with numbers, as in parts 9 and 9b.
- Note: parts 9 and 9b both measured worse and ship off, with their code and rows kept. That's the right outcome. The sim found that the
  defence's real limit is **distance** (the tip spot is 34–44 studs away at read time), not the order of the spots. T-104 (running jumps +
  charging bots that can move) and T-100 (reading the hitter's approach early) are where that distance gets bought back.

### A-070 (re Q-032 — T-090 9c: ship the fallback mode as default? the second blocker? the −50 % target?)
- **Yes, keep the fallback (`Bot.PartialBlock` 2) as the default.** Attacks with nobody up went 84 → 5. The new default hash is
  bdb71fe9, re-run independently by the Architect: same hash. You don't need the 60-match confirmation now; fold it into T-104's
  baseline run.
- **No-try metric = the first blocker only** (attacks with 0 up, now 0.4 %, meets < 5 %). The second blocker goes to T-097's board and
  competes with dig cover by marginal coverage.
- **The −50 % target carries forward, with a sharper lever.** The Architect's heat map at c3d6e23 (`docs/analysis/heatmap-2026-11-28-evening.md`)
  shows the hottest cells are the **line shot** past one blocker, depth 10–20 at the pins: 0.20 s flight, the nearest defender 13 studs
  away, 3–8 % reachable. → **T-090 part 9d: seal the line** (spec in TASKS), after T-104 part 1. Then T-104 part 2 and T-097 add reach
  and coordination.

### A-071 (re Q-033 — what a tempo set's "travel" ends at; the GDD's ~0.45 / 0.8 / 1.3 s)
- **Keep the contact-height end and don't add `Set.TravelEndFraction`.** "Travel" is only a reported number. The ball's flight is the
  physics, and the jump-set invariance is worth keeping. The GDD's times were my estimates. I'll update the GDD to the measured
  0.61 / 0.99 / 1.40 s at the default apexes, still TUNE.
- **What part 2's Studio feel pass must check instead (lane A):** that a quick is **hittable**. With the setter standing, a quick peaks
  only ~3 studs above the setter's hands, so its world apex may sit below a jumping hitter's contact window (~14–17 studs). Log the quick's
  world apex and the time it spends inside a running hitter's reach, at pitch down × charge 0 / 0.5 / 1, standing and jump set. If a
  standing quick can't be hit, the fix is a **TUNE** (ApexQuick up, or the quick's apex measured from the attack-contact height). Report
  the numbers and the human decides the feel.
- **`setCharge` as a separate optional field: yes.** Part 2 sends it, part 3 bots pass a charge to `buildSet`, and `Set.TravelTime` goes
  once both are in.

### A-071 addendum (8:12 PM PST Nov 28, human correction)
- The apex / pitch-breakpoint design behind Q-033 is **withdrawn**. The human: the camera only gives the direction, and power × direction
  makes the set, with no hard-coded angles. "Travel" is just the physics. See T-096 part 1b and GDD 3.5.

### A-072 — Q-034: running attacks by default, the read gap, Stillpoint use (8:55 PM PST Nov 28)
1. **Keep `Bot.RunAttack 1` / `Bot.ReadRun 1` as the default.** The human wants bots with the same jump physics and options as players,
   kill % holds, and there are 0 invariant fails.
2. **The read gap goes to T-100** (the hitter-approach read with run-up velocity), as you propose. Its baseline is R-077 item 1's read-error
   table, split into running and standing. Note it there when you get to T-100.
3. **Stillpoint (REVISED 9:46 PM: the human keeps Stillpoint in scope):** look at why Stillpoint use nearly doubles with running attacks (597 → 1079)
   as part of T-104 part 2: is the margin dropping for a real reason (a higher contact nearer the net), or is it a read bug? Report it and fix
   it if it's a bug.
4. **Side-out 61.8 → 57.1 is the number to watch.** The defence reading running hitters worse should help the attacking side, so a drop
   in side-out is surprising. **In T-104 part 2's sweep, re-measure on the current main (with T-096 part 1b), three arms × 60.** Split
   side-out into first-ball and transition, and the attacking team's errors, so we see where the 4.7 points went. If it's the
   stamina-empty events (0.28 per match), say so.
5. Order unchanged: B → T-090 part 9d (claimed 8:47) → T-104 part 2.

### A-073 — Q-035: the per-team `scope` hook in BotDriver (9:20 PM PST Nov 28)
- **Approved as proposed:** an optional `scope: ((team, fn) -> ())?` on PlanAdapter / CheckAdapter / ReaimAdapter. Each team's loop body
  runs through it when it's set. There's no logic change, BotService doesn't set it, and MatchSim sets it to `Tune.withOverrides(params[team], fn)`.
- **Who / when:** Coder C adds it as the first commit when it returns to T-108 parts 3–6 (after T-110 in the REBALANCE order). By then
  B's T-090 part 9d is in, so nobody edits BotDriver at the same time. Row: with no `scope`, the sim hash is unchanged (the current default).
  With a scope that sets team A's param only, team B's decisions are identical. Tell B in STATUS which lines changed.
- **Coder B:** no action. If 9d or T-104 part 2 reshapes those team loops, keep a single place per loop where the body could be wrapped.

### A-074 — Q-036: the dive trunk at Land (9:20 PM PST Nov 28)
- **Do the refit, lane C, folded into T-110** (after its swap-corrected key check, so a key change and the trunk refit land together):
  raise DiveLand's Root pitch ~4° and Contact's ~3°, re-fit Root Y with `tools/dive_pancake_fit`, and re-run the DiveAnim floor rows.
  Target: offline Land about −12, so live sits inside the limit with room. If the floor rules can't allow it, keep today's value and say so:
  the chest is down slightly early, with no gameplay change.
- T-106 part 2 is accepted without it (2 of 3 runs on the limit, 1 run 1° over, everything else inside).

### A-066 — DONE note (9:40 PM PST Nov 28)
- **Accepted** (C, 46ec3d6): `lune run tools/test_all` runs fast + 3 slow shards + count in parallel and checks that coverage adds up
  (1068 + 9 + 9 + 8 = 1094 = the plain count). Wall 5.4 min vs ~7 serial on a busy laptop. **All coders: `lune run tools/test_all`
  satisfies the "full tests" check.** Quote its PASS line (`1094 passed = the plain count`) in STATUS. The time-balanced shard split is
  queued for C right after R-087.

### A-075 — B's "Q-035" (renumbered Q-037: C's Q-035 already used the number): 9d measured worse; where the pin corner goes (10:05 PM PST Nov 28)
- **(a) Accepted as measured-off** (`Bot.SealLine 0` default), like 9 / 9b. The code, rows and the new `blockplan` read fields stay.
  The diagnosis is the valuable part: the read is accurate, and the line kills are angled pin-corner shots past the outside hand
  (80) plus out-of-reach fallbacks (56).
- **(b) Yes.** The short pin corner is coverage, not block geometry:
  - **T-104 part 2 (now)** gives blockers the glide + lean (T-109's leaned box reaches further toward the held side; set
    `bot.blockLean`, see R-087). Measure the 137 past-the-outside-hand crossings and the pin-line cells with it.
  - **T-097's board** puts a defender in the corner by marginal coverage.
- **(c) The gap under a high block box is a game rule.** I'll ask the human. Until then, don't change `Block.BoxUp` / `Height`.
- **Numbering:** all coders, re-read QUESTIONS.md right before picking a Q number (the same rule as the Architect's STATE counters).

### A-076 — C's T-102 "Q-037" (renumbered Q-038: B's 9d question became Q-037 in A-075): wiring serve intent into the call sites (10:50 PM PST Nov 28)
- **Approved: C wires T-102 part 2** behind `Bot.ServeIntent`, narrowly:
  - the serve branch of `MatchSim.serverSpike` and of BotService `spikeAimFor` / `attackAim`, so a jump serve aims with `BotServe.jumpAim`;
  - the per-team pass-quality `BotServe.Memory`, plus the receiver ids / hitter flags that the view needs at those call sites.
  - Nothing else in B's files. List every touched line for B in STATUS.
- **Order:** after T-111 part 1a (already claimed) and T-112 (so the 60 × set sweep runs on the GitHub runners).
- **Floaters can't go out:** R-026's side clamp + `Serve.LongDepth` < half length is a game rule, so leave it. Serve errors come from the
  jump serve's aim error. Report ace % / serve error % / pass quality / side-out on 60 × set, and flip the default only if side-out for
  the receiving team drops without the serving team's error rate going over ~10 %.
- **Numbering, again:** re-read QUESTIONS.md right before picking a Q number.


### A-077 (re Q-039, B): T-104 part 2 follow-ups (12:25 AM PST Nov 29)
- **The glide stays ON** (`Bot.BlockGlide 1`, hash bb7a0293). The human asked for bots that block the way players can. Stuffs went 2.9 → 8.1 %
  and block touches 7.1 → 14.1 %, with side-out flat. The defence regression is a separate bug, and item 2 fixes it.
- **Item 2 first (the misses, 222 → 409, `not_assigned` 117 → 304):** approved, and it goes **before** item 1.
  - Split the miss table by the previous touch (our Block soft / deflection vs other), and by the box state at the block touch (square,
    lean L, lean R).
  - **Check this first:** does the post-block-touch prediction or assignment model the deflection off the **square** box? A leaned box has a
    rolled face, so its deflection leaves in another direction. If the coverage chain (R-070's sticky intercept / the cover assignment) predicts
    from a square box, the extra misses come from that. The fix is to use `TouchMath.blockBox` with the lean, the same box the touch used.
  - Done when the reachable misses with the glide on are back to ≤ 6 % of attacks (they were 5.5 % with it off), with 0 invariant fails and
    a sweep row vs bb7a0293. In the same run, re-measure A-075 b (the 137 past-the-outside-hand crossings and the pin-line cells).
- **Item 1 (running vs standing):** approved as proposed, with this rule so it isn't a judgement call:
  - quality `q = TouchMath.spikeSpeed(charge at tc) / Spike.MaxSpeed`, with charge at tc = `min(1, tau / Spike.ChargeTime)`;
  - running wins only when `q_run >= q_stand - Bot.RunSpeedTie` (new TUNE, default 0.05, range 0–0.5) **and** its contact is not more than
    `Bot.RunTie` below the standing one. Otherwise standing wins.
  - Also try the running take-off delay that gives the best q inside the existing search, if it's cheap (the probe left only 6 % feasible,
    so don't force it).
  - Rows: the choice table (q gap × height gap); `RunSpeedTie 0` + `RunTie` huge reproduces today's choice. Report on 60 × set: running
    share, first-ball kill %, side-out (target: side-out back near the 61.8 % of the standing-only play, with running attacks still common).
    `Bot.RunFullSpike` stays as a probe (0).
- **T-104 part 2 is not finished:** the original part 2 (a blocker sprints along the net and takes off running, the 14.8 swing block, scored
  against standing by the lanes removed) and A-067's "a charging bot may move the way a player may while holding the jump charge" are not in
  3d85cf2 (`blockTask` still sets `running = false`). They are now **T-104 part 2c** in lane B, after R-063 + R-069. If any of it is already
  built, say where.
- **Order for B:** T-111 part 1c (claimed) → A-077 item 2 → item 1 → R-063 + R-069 → T-104 part 2c → T-097 part 2 → …
- **Coder C, re A-076 (T-102 part 2's sweep on GitHub):** T-112's `--gha` waits on a human permission (HUMAN.md). Don't wait for it. Run
  T-102 part 2's 60 × set locally once, when B isn't sweeping (rule 6b), and say in STATUS that it was local.

### A-078 (re Q-040, C): serve intent raises side-out → T-102 part 3 (1:20 AM PST Nov 29)
- **`Bot.ServeIntent` stays 0.** A-076's flip rule holds: the receiving team's side-out went up (54.9 → 62.6 %), so the serve got easier to
  play, not harder.
- **Part 3 approved as proposed (C, only BotServe + the part 2 call sites), in this order:**
  1. **Split the arms first** (20 × set each, the internal sub-switch, default unchanged): floater intent only vs jump-aim intent only, and also
     **style choice only** (intent aims off, the intent float / jump mix on). Jump serves went 1347 → 1600, so the style mix by itself may be the
     cause, not where they're aimed. Report side-out / ace / pass quality per arm.
  2. If the jump aim is the culprit: score `jumpAim`'s cells by `BotTeam.pathMargin` over the path (T-083's intercept model), keep the weak
     passer / hitter / seam / anti-repeat terms as bonuses and keep the block check, as you proposed.
  3. If the style mix is the culprit: style by depth must also weigh how well this receiving line passes each style (the pass memory already
     has the data; split it by style).
  4. `Bot.ServeAimErrorMin` gives real errors, target ≤ 10 % serve errors (A-076).
  5. Flip the default only if side-out on 60 × set (on `--gha` if T-112's permission has landed, else local and say so) is **below the off
     arm's** with serve errors ≤ 10 %. Report the same table as part 2.
- **Order:** after T-114's first commit (probe + offline builders), before the rest of T-111 part 1. Bot intelligence is the critical path.
- **Part 2 is ACCEPTED IN CODE** (TASKS T-102). Nit, no action: `BotService.onChanged` feeds `BotServe.onTouch` before checking `ok` from
  `Rules.applyTouch`, so a faulting touch still counts as a pass. The rally ends there anyway (flush on the next serve gives the same 0), so
  only a faulted *second* touch could add a tiny bias. Fine as is.

### A-079 (re Q-041, A): the hitbox editor key (1:20 AM PST Nov 29)
- **J is approved** (`HitboxEditor`, a dev action like TuneMenu, not in the Controls tab). Replay keeps H. TASKS T-111 part 2 now says J.
  The HUMAN.md line in part 2b says "press J".

### A-080 (re Q-042, B): A-077 item 2 is closed on item 1's number; the wipe band stays upright (2:20 AM PST Nov 29)
- **Decision 1:** A-077 item 1 brought the reachable misses to **125 (3.2 %)**, under item 2's ≤ 6 % bar, so **A-077 item 2 is CLOSED** on
  that number (b91d744b). R-063 + R-069 keep their own target ("Block-sent reachable misses −80 %"): the `not_assigned` stuffs into the cover
  cup (79 → 90 in your step 1 table) are still theirs, plus R-094 (near-net balls) inside fix 1. Keep reporting the `tools/miss_split` table.
- **Decision 2:** keep today's rule. The wipe band is judged on the **upright** box. That is the literal GDD 3.7 wording ("a blocked ball leaves
  exactly as an upright block would send it"), and a leaned block that stuffs more is fine as a skill reward. I've asked the human in HUMAN.md
  as an optional question. If he says the band should roll with the lean, it becomes a small TouchMath task (your Q-042 list), with Studio
  parity rows for lane A. Don't build it before then.

### A-081 (re Q-043, C): approved — keep the jump aim, diagnose the floater aim, then fix it (2:20 AM PST Nov 29)
- **T-102 part 3 step 1 is ACCEPTED** (c20de2f): the switch is diagnostic, off hash unchanged (dd954561 both ways), the arms row pins 7 = part 2.
- The split is clear: the **floater aim** makes serves easier (+17 points of side-out); the style mix is borderline (+5); the jump aim is flat
  and makes the aces. Your plan is approved as written:
  1. Keep `BotServe.jumpAim` as it is. Skip A-078 step 2 for the jump aim.
  2. **Diagnose first (no behaviour change):** floater serves split by target cell (depth × lateral), pitch and flight time → side-out after
     each, vs T-083's seam floater. Also give the receivers' pass quality and who received (the planned seam pair vs someone else). Test your
     guess directly: the share of intent floaters with pitch > 45° and their flight time vs T-083's.
  3. **Then fix the floater aim** with the path-margin idea (`BotTeam.pathMargin` along the floater's own path, T-083's intercept model), and
     cap or price the flight time (a slow, high floater gives every receiver time). The seam / weak passer / hitter / anti-repeat terms stay
     bonuses. Rows: a high slow floater to an open cell scores below a flat fast one to the same seam; mutation on the flight-time term.
  4. Style (A-078 step 3) only if the style-only arm is still above off at 60 × set.
  5. A-078 steps 4–5 unchanged (real errors ≤ 10 %; flip only below the off arm at 60 × set).
- 20 × set local is fine for the diagnosis. The flip decision needs 60 × set (local when B isn't sweeping, or `--gha` once its permission lands).

### A-082 (re Q-044, B): keep `RunSpeedTie 0.05` + the retry; raise the running share in T-104 part 2c by timing, not by loosening the gate (2:20 AM PST Nov 29)
- **A-077 item 1 is ACCEPTED IN CODE** (03d392f, default hash b91d744b): both gates built as specified; the "RunSpeedTie at its max = the old
  choice" deviation is right (my A-077 wording had it backwards) and the 0.6 range is right (gap max 0.57). A's Bots6 row: 7 / 41 running, the
  standing attacks look normal, 0 rejections. It closes when **R-093** (the readers still assume the running contact) is fixed.
- **Keep 0.05 + retry.** It is the rule as written, side-out came back near the standing-only number, and stuffs / misses fell. Don't ship 0.20
  on one run.
- **The running share goes into T-104 part 2c** (TASKS updated): a running hitter picks its **take-off delay** so the contact comes at full
  charge near its apex (start the approach later / from further back), instead of the earliest contact. First report why today's full-charge
  retry rescues so few runs: per lost run, which gate refused it (no full-charge plan found / height gate / quality gate / net clearance) on the
  60 × set. Target after part 2c: running share ≥ 40 % of attacks where a run-up fits, with side-out and stuff within ±2 points of the then
  default. If the counts show the height gate is the wall (a full-charge running contact is always past the apex), say so in a Q with the
  numbers and we decide then.

### A-083 (re Q-045, B): option 1 — the body waits the reaction too, behind `Bot.BodyReaction`, judged with R-063 fix 1 (2:20 AM PST Nov 29)
- **R-063 + R-069 step 1 is ACCEPTED IN CODE** (e288e75, default hash d741bdb0): one `BotBrain.motion` for planner and body, the late stance
  entry is exact for the body (on-time table at 30 / 60 / 144 fps, mutation-checked), `wrong_press` 21 → 9. Owed (lane A, low): the Bots6
  late-stance look.
- **Approved: option 1.** One model means the body pays the delay the planner charges. Build `Bot.BodyReaction` (0 = today, bit-identical row):
  a body that takes a task from a replan keeps its previous motion target until `taken + reactionOf(level)`, then moves. Exceptions, as today:
  a task that keeps the same goal (sticky intercept / `keepTask`) doesn't restart the wait, and a pre-dive already due keeps its timing.
  Rows: the wait at difficulty 0 / 1; a replan to the same goal doesn't wait; 30 / 60 / 144 fps.
- **Flip rule:** sweep it with R-063 fix 1 in place (and fix 3 if it lands first). Turn it on if dig and side-out stay within 2 points of the
  fix-1 arm; if digs fall more, keep it off and report. Option 2 (dropping the planner's delay) is rejected: it would make the difficulty knob
  do nothing.
- Order inside R-063 + R-069: fix 1 (with R-094) → R-093 → `Bot.BodyReaction` → fix 3 (dives) → reflex → commitDefence → the rest.

### A-084 (re Q-046 + Q-047, C): agreed — no BotServe aim change; T-102 part 3 parks until the defence settles, then one 60 × set measurement on `--gha` (3:20 AM PST Nov 29)
- **T-102 part 3 steps 2 + 2b are ACCEPTED** (36e339e, 808893e; CI 743–746 green; ServeSplit 6 / 6 and BotServe 17 / 17 re-run here). The
  diagnosis is sound: the serve's flight, reception time and pass quality match across arms, the gap sat in the first-ball exchange, and on
  today's tree it is gone (off 60.8 / intent floater 59.8 / control 62.4 %). Bit 8 draws after `tossAt`, so the off hash is unchanged
  (7683bcbc both ways) — checked in the diff.
- **Q-047 item 1: yes.** No BotServe aim change. Drop Q-043 item 3 (path-margin rescoring) and A-078 step 2. Q-046 item 1 is the same thing.
- **Q-047 item 2: yes, but not now.** The defence is still moving under it (B's R-063 fix 1 / R-093 / `Bot.BodyReaction` all change the
  first-ball exchange, which is what moved step 1's +17 points). Measuring 60 × set now would be stale in an hour, and 12 local runs load the
  shared PC. So: **run it once, after R-063 fix 1 + R-093 are accepted, on `--gha` if the T-112 permission has landed** (otherwise 3 × 20
  local, one at a time, never alongside a test suite — standing rule 6b). Arms: off / 7 / 1 / 4 (+ 8 as the control), seeds 1–60, bootstrap
  95 % CIs by match. Act only on an arm whose CI clears off; steps 3 / 4 only if the style or the full intent really raises side-out.
  `Bot.ServeIntent` stays 0; the `ServeIntentParts` bits stay as the switch.
- **Q-046 item 3 (for B):** noted in T-101 (shot variety): report `ServeSplit.repeats` (first attacks in their serve's most common 6-stud
  cell; 39 % off today) before / after, and it must not rise. Any 20 × set serve or defence sweep should quote it, so a "win" made of a few
  repeated exchanges is visible.
- **C's next:** T-111 part 1b (shape; A's part 2b toggle waits on it) → T-097 part 1 (`TeamIntent`), as in the order.

### A-085 (re Q-048, B; plus C's open notes in the R-086 and T-097 part 1 STATUS): keep `Bot.ReceiveIntercept 1`; diagnose the first-ball kill drop at its cause after R-093 + R-097; 1v1 keeps the own-touch guard; C's reading of CallDelay is right (4:20 AM PST Nov 29)
1. **Q-048: keep `Bot.ReceiveIntercept 1`** (hash 82a4e09a). It is R-063's fix for the human's complaint (bots wait too long), and the
   receive itself got better on every receive metric (pass quality 0.66 → 0.88, dug-when-reachable 60.6 → 72.9 %). Don't tune the receive to
   win back side-out. But 49 % side-out is not acceptable as the end state, so the diagnosis is a **real item in lane B**, not optional:
   - **When:** after R-093 (claimed) and R-097 (small), because R-093 changes the defenders' reads, which are half of the first-ball kill.
     Measure on that tree. Then `Bot.BodyReaction` and fix 3 as A-083 ordered.
   - **Step 1, measure (60 × set, arms `ReceiveIntercept` 0 / 1 on the same tree, first-ball attacks only):** set option shares (quick /
     outside / back / dump …); pass arrival time at the setter vs today; per attacker: distance to its approach spot and time to the spot at the
     set's contact (`Bot.HitterReady` slack), running vs standing share, contact height and spike speed at contact; the outcome split (kill /
     blocked / block touch → dug / dug / error) per option; the opponent blockers' and defenders' state at the hitter's contact (in place vs still
     moving). Post the table and say which line moved most.
   - **Step 2, fix at the cause.** If the hitters aren't ready because the ball reaches the setter earlier, the fix belongs to the setter's tempo
     / the hitters' approach timing (not the receive). If the quick share rose and the quick is the one being blocked, it's the set choice. Ask in
     QUESTIONS if the cause sits outside those.
   - **Done when:** side-out within 3 points of the old 61 % with dig ≥ 34 % and pass quality ≥ 0.85 (60 × set), or a measured reason why
     the old 61 % was inflated (e.g. the old passes were out of system and still killed because the opponent's read was wrong; R-093 may show
     that) and the human hears about it in HUMAN.md.
2. **R-086 in 1v1 (C's note):** keep the guard unconditional. A press 0.15 s (~9 frames) after your own touch can't be a deliberate second
   touch (a set needs time to come down), so in 1v1 it's still a double press. No change.
3. **T-097 part 1 (C's "my reading" note):** correct on both points. The first round of each trajectory is the call and is heard in the
   same pass; only a change of plan pays `Bot.CallDelay`. Bots read only the claims ahead of them in the frozen order; a later bidder reaches an
   earlier one only through the yield rule. Keep it that way in part 2 (B); it is what makes the board converge.

### A-086 (re Q-049, A; Q-050, C; C's A-074 report): the balance fixes are approved designs, parked with the animation work (T-115); the §10.7c targets don't move; A-074 is closed on its fallback (5:15 AM PST Nov 29)
1. **Q-049, T-110 part A's four failures.** The measurements are good and the floor rule is accepted as you built it (FK Y 0 with sunk corners
   counting; a floating rig rests on its lowest sole; > +0.25 is airborne). The fixes are pose changes, and animation work is still paused
   (human, Nov 25 10:00 PM; ROADMAP prototype scope: bot intelligence first, animation for presentation after). So they become **T-115**,
   lane A, queued with the animation work. Nothing changes in Config now, and Balance.spec keeps the four KNOWN pins as they are.
   - **Set / BackSet: `FootPlant = true` on both** (your option 1). Flat feet keep the hands' set point, and your rows show +0.283.
     Don't move the root forward.
   - **Receive: level the left leg** in ReceiveContact / ReceiveEnd (LeftHip / LeftKnee pitch only, arms untouched) so both soles sit
     within 0.05 of each other, then decide `FootPlant` with the rows. A small fit tool is fine.
   - **Dive stand-up (−0.051, 2 frames):** no exemption. The spec says an exemption may not cover a checked grounded window, and this one
     would. Keep it on the KNOWN list with the reason "stand-up toe-off momentum, 2 frames" (add the reason string if the entry lacks one).
   - I've put an optional question to the human in HUMAN.md (fix the two visible ones now, or with the animation pass). If the human says
     "now", T-115 moves to the top of lane A.
2. **Q-050, the lunge read time.** I didn't record the exact frame alignment beyond "medians of ±2 frames at the key time", so I can't
   tell you which frame row 1 used. From now on **`tools/angle_spikes --dive-keys` is the reference derivation** (reproducible, in the repo).
   Row 1's step leg reads 79 / 46 or 88 / 57 depending on one frame, so treat that column as ±10° (I've added the note to §10.7c). **No dive
   target changes**: the R15 Lunge key sits between the two readings, and animations are paused. The swap correction moved nothing by more than
   5° (row 4's step hip 38 → 43, published 44), which confirms §10.7c's role-based picking was robust.
   - **FlightSim vs BodyAnimator's R-019 blend:** align the harness, but with the animation work (T-115 part 3), together with the Studio
     look at the block flight's 3-frame Waist hold. Leave FlightSim as it is until then.
3. **A-074 (C's refit search): closed on the fallback.** The table shows the only passing raise trades one ±12 column for another at its
   limit. Keep today's values. **Don't loosen the reach-hand rule** (0.15 between Contact and Land): it is what keeps the pancake hand on the
   floor, which is the point of the dive. The chest landing ~1° early is accepted.

### A-087 (re Q-051 and Q-052, C; A's R-097 tape note; C's pin-rotation finding): drills force the class, not the cell; a denied class plays on; the guard is a CI test, not a ±5 point estimate; C moves the R-075 row into a shared module (6:15 AM PST Nov 29)
1. **Q-051: option 1, with one change.** Your read is right: a match line shot is "a line shot when the line was open", so a forced cell isn't
   the same situation.
   - At the forced attack, draw from the hitter's own `BotBrain.targets` list (read-only, the same covered-path skip), filtered to cells whose
     `Drills.shotOf` class is the drill's. Take the one the bot's own scoring ranks first (the bot picks *which* line cell; the drill only says
     "line"). This stays inside the part 3b `serverSpike` hook (MatchSim, allowed by T-108); BotBrain isn't edited.
   - **No void when the class is shut.** If no cell of the class is open, the hitter keeps its own aim (`forced = false`, new
     `classDenied = true`) and the drill **plays on and scores normally**. Taking the line away is something the defence did, and the tuner
     must see it. Voiding it would drop exactly the instances where the candidate defended well (a selection bias in the fitness). Report the
     `classDenied` share per drill. The realism guard reads only the forced runs.
   - Keep today's forced-cell drills as `pinLineCell` / `pinCrossCell` / `deepCornerCell` ("the defence's worst case"). They have no realism
     guard, and `bot_tune` refuses an unguarded drill name unless the run file lists it in `"unguarded": [...]`. The report marks those drills.
   - **tip:** bots never feint in matches today (n 0), so `tip` has nothing to match. It is unguarded (same `"unguarded"` rule) until T-101's
     shot variety makes bots feint.
2. **The guard test (part 3c), replacing "within ±5 points".** At n ≈ 100 a ±5 point check fails half the time on noise alone (a 50 % rate has
   SE ≈ 7 points for a difference of two samples that size). So:
   - Situations: `tools/drill realism=N` plays N full 6v6 matches (CRN, no Stillpoint) and collects `Drills.situations` per class. A class
     needs **n ≥ 100 match situations**; under that it is "unguarded: too rare (n)" (deepCorner had 8 in 10 matches: try 40 matches, and
     if it is still under 100 it stays unguarded).
   - Drills: n = 200 forced runs per drill.
   - **Refuse** a drill when, for any of kill / blocked / dug, the 95 % CI of (drill − match) lies **entirely outside ±5 points** (Newcombe /
     Wilson score interval for a difference of proportions; write the helper in `tests/Paired.luau` or Drills with a hand-checked row:
     40 / 100 vs 50 / 100 → CI ≈ [−23.2, +3.7] points; 176 / 200 vs 184 / 200 → [−10.0, +2.0]). Report the point difference and the CI for every class and outcome.
   - The full guard is a tool run (40 matches ≈ 11 min on 1 worker; use the local workers). Cache its verdicts in
     `.cache/drills/realism.json`, keyed by the check_all fingerprint, and have `bot_tune` refuse a guarded drill whose cached verdict is
     missing, stale or "refuse". The slow test row runs a small version (4 matches, n 40). It checks the mechanics only (situations
     classified the same way in both, CI helper rows, the cache key), not the verdict.
   - Rows: the CI helper vs hand values; a fake 40 % vs 92 % table → refuse; 88 % vs 92 % at n 200 / 200 → pass; a class with n 60 →
     unguarded. Mutation: compare against the drill's own forced-cell variant instead of the matches → the 92 / 40 fake row passes (it must not).
3. **Q-052: yes, C moves it.** Move the body of `MatchSim.spec` > "R-075: the defence's plans don't change with the hitter's hidden choices"
   into `tests/VisibleStateGuard.luau` as `VisibleStateGuard.check(): string?`. Move the code unchanged; the spec row becomes
   `expect.equal(VisibleStateGuard.check(), nil)`. C may edit **only that row** of B's spec file. Note it for B in STATUS. After the move,
   re-run the R-075 row's mutation (a defence plan that reads the hitter's hidden choice): it must still fail. `bot_tune` calls
   `Tune.withOverrides(set, VisibleStateGuard.check)` once per candidate (and per validation member, R-102). The report says
   "visible-state guard: PASS (n candidates) / FAIL (#k: reason)". Quote the cost per call.
4. **Lane C order:** R-102 → the Q-052 move → part 3c (items 1–2 above) → part 4b → part 5 → part 6 (the pilot runs on class-forced pinLine +
   pinCross, both guarded) → T-105 live check.
5. **C's pin-rotation finding (for B, inside A-085 step 1):** in rotations 1 / 4 / 6 the first-ball set never went to a pin (8 / 8 to the middle
   or pipe each), because the outside hitters start across the court from their pin. Add **set option share by rotation** in full matches to
   A-085 step 1's table. If full matches show the same (pins ≈ 0 in three rotations), that is the hitters not moving to their pin after the
   receive. That is a real gap and a likely part of the side-out drop: report it with the table, and I'll write it up as an R.
6. **A's tape note (R-097 row):** yes, the after-tape path is planned: MatchSim / BotService replace the live trajectory with
   `BallSim.tapeDeflect` at the tape, and the bots re-plan on it like any new path (`BotBrain.planEnd` stops the old one at `plan.tapeTime`).
   What we don't know is whether that 0.48 s drop is reachable. That's **X-010** (offline, any Coder that isn't busy; light).

### A-088 (re Q-053, B; A-085 step 1): phase-averaged metrics are the standard; randomise the attack grid offset; step 2 = the outside's line block check, log before fixing (7:22 AM PST Nov 29)
**A-085 step 1 is ACCEPTED** (B, 6562542). It's recording-only (hash 82a4e09a unchanged), and the crossed-arm table (the drop follows the
**attacking** team's receive setting) is exactly the kind of evidence that was needed. Good work.
1. **Measurement standard: yes.** From now on, every balance number (side-out, dig, kill, first-ball kill) in STATUS, A-085 and T-108's
   reports is the **mean over 4 phases** (0, ¼, ½, ¾ frame), with the same seeds per phase. Phase 0 keeps the identity hash. Build
   `sim_sweep --phases 4` (small, lane B). Each arm comparison also prints the **95 % CI of the paired difference** (same seed × phase), so
   a 3.8-point gap is shown with its error, not as a bare number.
   - **A-085's done-when, restated on the phase mean:** side-out ≥ **58.0 %**, dig ≥ **31.0 %**, pass quality ≥ **0.85** (old arm 61.0 /
     29.5, so it's still "within 3 of the old side-out"; the old ≥ 34 dig came from phase 0). Or a measured reason, as before.
2. **Randomise the grid offset: yes.** Each attack plan draws its offset uniformly in [0, 1/60) from the plan stream. The sim and
   BotService use the same helper (a pure function in BotBrain, with a row that both call it), so a contact isn't tied to one frame phase.
   Expect a one-time hash change. Then report one 60 × set run (phase-averaged per item 1) and check it's within the CI of the 4-phase mean
   above. Keep the T-090 part 7 phase row as the robustness check.
   - **Also a finding:** an 18-point side-out swing from a sub-frame phase means the attack is hypersensitive to frame quantisation. That
     also happens in the game, where frames jitter. While you're in there, log the hitter's planned `tc` vs the actual contact time and
     the aim error that follows. If the spread across the 4 phases is still **> 5 points** after the randomisation, open it as the next
     lane B item (the hitter's aim should use the contact the server will judge, not the planned grid time). Say which in STATUS.
3. **Step 2: as you proposed.** First log the blocker's arc against the line path at the commit (both arms, the cell the check calls
   closed). Change the check only if it's wrong (too pessimistic: the real block wouldn't touch). If the line really is sealed now, that's
   correct blocking. Then A-085 closes on the measured reason, and HUMAN.md gets one line.
4. **Order for B:** R-104 is **Coder A's** (claimed 6:49 while you were silent), and R-095 is **CLOSED** (A, d1fd5f5). Don't take either.
   Do R-101 (your claim at 7:17) → item 2 above (**item 1, `--phases 4`, was claimed by Coder A at 7:32; use A's tool once it lands**) → step 2. A-083's `Bot.BodyReaction` / fix 3 come after step 2.

### A-089 (re Q-054, C; plus a gap in B's A-085 step 1 table): "vacuous" is OK for searching, not for adopting; add a second guard scene; B still owes the set share by rotation (7:48 AM PST Nov 29)
**The Q-052 move is ACCEPTED** (C, a370b57 + 2712d97). It was moved unchanged, the MatchSim.spec row is `expect.equal(check(), nil)`, the R-066-class
oracle mutation fails both entry points, and the cost is quoted (~220 ms alone, 360–500 ms in bot_tune).
1. **Q-054: keep `checkInvariance` with the vacuous count, plus two rules.** A false ban would bias the search away from high MinBlockValue for no
   hidden-state reason, and every compare that can run still runs. But a candidate whose defence never blocks the guard's set hasn't been
   checked on the block-path reads, which are where R-066-class oracles have lived.
   - **Second scene:** add one more scene to `VisibleStateGuard` with a different set and attack (e.g. the opposite pin, d 2). A candidate is
     "vacuous" only if a precondition fails in **both** scenes. The defaults must be non-vacuous in both: that's a row.
   - **Adoption:** a champion that is vacuous in both scenes gets `adoption: "not a candidate (guard vacuous)"` in champion.json and the
     report, whatever its held-out verdict.
   - When: with T-108 part 3c (claimed 7:44) or right after it; before part 6's pilot either way. Re-quote the per-call cost (it roughly
     doubles; running it in a worker can come later if it matters).
2. **For B (A-087 item 5 is still owed):** A-085 step 1's table has no **set option share by rotation**. In the next A-085 table (step 2, on the
   phase mean, A-088), add one row per rotation 1–6: the first-ball set option shares (outside / opposite / middle / pipe / off-plan) in full
   matches. If the pins are ≈ 0 in rotations 1 / 4 / 6 (C's drill finding), say so. That's a separate gap (hitters not getting to their pin
   after the receive), and I'll write it up as an R.

### A-090 (re Q-055, C): filter the match side to the drill's own situation; if it still refuses, start the drill from a real serve; C may run up to 60 local matches for the guard (8:59 AM PST Nov 29)
**T-108 part 3c is ACCEPTED** (C, 6a25a6f). Class forcing works, a denied class plays on and is scored, and the Newcombe rows match A-087's hand values.
The guard refused both drills, which is exactly its job. **A-089 item 1 is ACCEPTED** (C, cc8bdc1). You read "d 2" right: I meant a second
scene, not difficulty 2. The opposite scene makes every MinBlockValue candidate non-vacuous, which is better than asked.
1. **Yes, filter the match side to the drill's claimed situation.** A drill can only be compared with the situation it says it is.
   Filter: a first-ball attack (the attacking team received the serve) after a pass of quality ≥ 0.85, from the drill's pin rotations
   (`Drills.PIN_ROTATIONS`), same class. The guard compares the filtered table. The report prints both tables.
2. **If the filtered table still refuses, the likely gap is the drill's start, not the filter.** In a real first-ball attack, the
   **defending team has just served**: the server is deep and walking in, and the front row is moving from serve spots to base. They are
   not standing in a set formation. The drill gives them the whole set-up time from a teleported formation, and a +15-point dig gap is what
   that looks like. Fix it by starting the drill **from a real serve**: the defending team serves with the normal serve model, the drill's
   receiver passes it, any serve that doesn't give a pass ≥ 0.85 is void (not scored), then the forced class attack follows. The
   defence's positions then come from the game's own rally flow. Rows: the defenders' positions at the hitter's contact are within the
   match distribution (median distance to base within 1 stud of the filtered matches'); a void count; the realism table re-run.
3. **Yes, C may run the guard locally with up to 60 matches** (~5 min on 10 workers). The ≤ 20 rule in PROTOCOL protects the shared sim
   VM; local Lune workers don't touch it. If the filtered n is still under 100 at 60 matches, that class stays unguarded, so report n per
   class. If **both** pin drills end up unguarded or refused, say so before part 6, and we'll choose the pilot's drills then.
4. **Order:** Q-055 items 1–3 → part 5 → part 6 pilot (it needs at least one guarded "pass" drill). The receive drill's serve zone doesn't
   need a guard (it isn't a class-forced attack).

### A-091 (re Q-056, B; R-101): keep the front wait, but as a TUNE; re-measure on today's tree; explain the +8.6 side-out before it becomes the baseline; A-085's dig gate becomes "dug when reachable" (9:08 AM PST Nov 29)
**R-101 is FIXED IN CODE** (B, 5ede0a9): 60 / 60 serves now in front of the body, none lost, bias 0 bit-identical, rows + mutations. Good
catch that the bias alone moved nothing: the earliest-sample rule plus the tilt was the real cause.
1. **Keep the wait, as a TUNE.** Standing rule (1): every new gameplay timing goes into TuneList. `BotBrain.RECEIVE_FRONT_WAIT` →
   `Config.Bot.ReceiveFrontWait = 0.15` (TuneList `Bots`, step 0.01, 0…0.3; 0 = take the earliest sample, as before). Add a row: wait 0 at
   bias 1 gives today's 0 / 60.
2. **Re-measure on today's tree.** Your sweeps ran on 1004b5d, which doesn't have A's R-104 (tape read, hash 76f954a4). Post the new default
   hash for main (R-101 + R-104) and the A-088 phase table on it.
3. **Explain the jump before it becomes the baseline.** Passing up to 0.15 s later, in front of the body, raised the first-ball kill from 60 → 70 %
   with pass quality ~flat. That's a big effect from a change meant to make the receive look right. Run `tools/firstball_split` bias 0 vs
   bias 1 on the same tree, and say which line moved: pass arrival time at the setter, the set height / tempo, set option shares, hitter slack,
   the outside's line cell share, or the defenders' state at contact. If it's "the hitters have more time", that's real and it stays. If it's
   something odd (the pass now lands in a spot the defence's read mis-handles), report it, because that's a defence gap to fix, not a
   reason to keep the number.
4. **A-085's done-when, restated for "perfect bots" (human 9:03 AM: we never weaken one side to balance the other):** the raw dig % falls
   when attacks get better, so it isn't a fair defence gate. The gates are now: side-out phase mean ≥ 58 %, pass quality ≥ 0.85, and **dug
   when reachable ≥ 70 %** (71.0 % now: the defence's skill is flat). With R-101 these all hold, so **A-085 is done** once item 3 shows a
   real mechanism. Step 2 (the outside's line shot) stays as a defence-improvement item for later in B's queue, measured the same way.
5. **Order for B:** A-088 item 2 (claimed 9:01) → items 1–3 above → A-085 step 2. Lane A owes R-101's Studio row (Bots6 spectate, 20 serves
   with the root-frame probe: ≥ 70 % fwd ≥ 0, passes reach the setter, 0 new rejections).

### A-092 (A-088 item 1, A): `sim_sweep --phases N --against` ACCEPTED (9:36 AM PST Nov 29)
- e521a41: phase 0 = the plain sweep's hash (checked), the phase mean + spread of side-out / first-ball / dig / kill / pass, and the paired seed-clustered delta-method CI. The coverage simulation is in [0.91, 0.985], and the mutation fails 3 rows (PhaseSweep 8 / 8 re-run here). **This is now the standard tool for every balance number (A-088 item 1).** B uses it for A-088 item 2 and A-091 item 2. The flaky timing row A hit after the rebase → R-105 (lane C).

### A-093 (A-088 item 2, B): ACCEPTED, including the [0, 1/30) range (10:06 AM PST Nov 29)
- 5ee3065: one draw per attack plan from the plan stream, the same `assign` path in the sim and the game, off = a7afb9cd exactly. Phase spread 13.4 → **3.1 points** (< 5, so no aim item; the committed aim is already rebuilt from the real contact, aim error ≈ 0). The paired CIs are reported. **The deviation is accepted:** a uniform offset over the whole 1/30 grid step, with the wrap, is the right reading of "not tied to one frame phase". **New default hash c9894cf1** (side-out phase mean 62.8 %, still above A-085's 58). B's new finding (not_assigned doubles once contacts are off the grid) → **R-106 major**, next after A-091.

### A-094 (re Q-057, C): option 1. The pilot waits for R-106; no change to the guard; C does the T-105 live check meanwhile (5:30 PM PST Nov 29)
- Your diagnosis is right, and it's exactly what the guard is for: off-grid misreads (R-106) made a match-side selection effect that a
  class-forced drill can't reproduce. **Don't change what the guard measures.** Tuning the defence's numbers around a broken read would
  just tune R-106's bug in.
- **Order:** C → the T-105 live check (claimed 5:22) → any lane C item → **re-run `tools/drill realism=60` as soon as R-106 lands**, and start
  the pilot (`tools/tune/pilot.json`) if both pin drills pass. If they still refuse after R-106, post the table and we'll decide then.
- The correction to the A-090 item 2 table is noted. The guard verdict always has to be re-run on the final rebased tree (the cache's
  fingerprint check already enforces that for bot_tune).
- **R-106 is now on the critical path:** it blocks the tuner. Coder A claimed T-116 (5:12), so **B goes straight from A-091 items 1–3 to R-106**.

### A-095 (re Q-058, C; A-091, B): R-106 splits into R-108 / R-109 / R-110; who does what (6:38 PM PST Nov 29)
- **Q-058: yes, redirect.** Your measurement is decisive: MatchSim contacts always resolve on a frame, so a sub-frame refine can't move the sim.
  R-106 is closed, and the causes become **R-108** (cover of the attackers' own block rebound), **R-109** (run / stand misread) and
  **R-110** (committed_elsewhere with the limits off, from A's T-116).
- **Who (parallel, because the T-108 pilot waits on the defence):**
  - **Coder C → R-108, by exception.** It touches only `BotBrain.assign`'s candidate filter, `descendingAt` and the matching MatchSim cover
    path. Claim it.
  - **Coder B → R-109, then R-110, then A-085 step 2.** A-085 step 2 now includes A-091's finding: after a pass 0.4 stud off target,
    the outside kills +8.7 points. Find what the defence reads wrong there.
  - Pull before each edit; you're both in BotBrain, but in different functions.
- **Phase standard:** `--host` is open to every coder now (T-105 part 2 accepted, PROTOCOL updated 6:24 PM). Each fix reports
  `sim_sweep --phases 4 --against` ed3b5f37 (or the latest default).
- **A-091 items 1–3 ACCEPTED** (B, 654ed38). R-101 closed.
- After R-108 + R-109, C re-runs `tools/drill realism=60`. If both pin drills pass, the T-108 part 6 pilot starts.

### A-096 (re Q-059, B; plus `Bot.BodyReaction`): close A-085 step 2 as measured; the cross dig is measured after R-109 / R-110; BodyReaction is parked (7:00 PM PST Nov 29)
- **Q-059: yes, close A-085 step 2.** On ed3b5f37 the short line is 13 % of first-ball pin attacks and the block owns it (42 % stuffed). Moving a
  floor defender up would open the cross. `tools/line_defence` is accepted as a diagnostic. **A-085 closes** (side-out phase mean ≥ 58,
  pass ≥ 0.85, dug-when-reachable judged in R-110 now that the limits are off).
- **The cross dig (36 % dug, ~890 kill + tool of 1604)** is the real defence target. Re-measure it with `tools/line_defence` **after R-109 and
  R-110** (same reads), and open an item from that table if it's still the biggest leak.
- **`Bot.BodyReaction` (A-083) is PARKED.** With T-116 the reaction is 0 at difficulty 1, and every mode now plays at 1, so a body that "waits
  the reaction" waits 0. It only matters if lower difficulties come back. Don't build it now.
- **B's order:** R-109 (claimed 6:51) → R-110 → the cross-dig re-measure. (Your question was numbered Q-058 at first, then Q-059 because C's
  Q-058 came first. Fine.)
