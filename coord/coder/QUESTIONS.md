# Coder questions & proposals

> Owner: **Coder**. Format: `### Q-### — short title` + context + your proposed answer. Architect replies in `coord/architect/ANSWERS.md`.
> Answered questions (an A-### cites them) live in `coord/coder/archive/QUESTIONS-answered.md` (T-123; grep by ID).



### Q-071 — T-123 part 3 (0a): CRN is not the ~40 % gain on the 4-phase standard; keep `--crn` default 0?
- **Measured** (T-123 part 3 slice 0a STATUS-C, 60 seeds × 4 phases, board 0 vs board 1): CRN on raises the per-seed r of side-out from
  −0.06 to +0.31, but the SD of the per-seed difference only moves 4.8 → 4.6 pts (CI half-width 1.25 → 1.2). Seeds for the same CI
  ∝ SD²: about 8 % fewer, not ~40 %. Kill / dig: SD 3.0 → 2.9 / 2.9 → 3.1. The audit's 11.0 → 8.3 was 20 seeds of one phase; the
  4-phase mean already averages away much of the shared-rng noise.
- **Proposed:** keep `SimSweep.DEFAULT_CRN = false` (old hashes, every cached baseline stays usable, no flag day for B's open sweeps); the
  switch stays (`--crn 1`, `--against` refuses a CRN mix). Revisit if 0b/0c/the stopping rule want it. If you'd rather have it on for
  the small gain, it is a one-line flip (new default hashes are in the STATUS entry).
- **Also found (not lane C, for A / B):** CRN on, board 0, phase 0, seed 8522 hit a MatchSim invariant at rally 40: `blue (receive) pick
  (16.50, 0.00, 16.00) touched no defender box (nearest box miss <= 0.02 studs)` (`.cache/t123p3/b0-on/p0/w5/match-8522-60.jsonl` on
  C's clone; reproduce with `lune run tools/match_record <dir> 1 8522 set 60 1 6 0 crn=1`). A map-vs-reality tolerance edge from the
  T-092 slice 2 / R-152 map; CRN only changes the draws that reach it. CRN-off sweeps: 0 failures.

### Q-072 — T-096 part 3: the Medium / Quick spike is weak because the hitter only starts its jump after the set. Do the setter-call rule next (before the pin slide / capped fall-back), and raise the tempo contact height? (Coder B, 2026-11-30)
- **Measured** (the kill table's new timing columns, MaxSpeed 56 flag-1 logs, 60 × set × 4 phases; STATUS-B "Medium-tempo hit trace"):
  every hitter makes its attack plan **0.017–0.03 s after the Set touch** (touch 3's replan on the real set). From there:
  | label | lead (set → spike) | jump charge | full-charge jumps | tau (take-off → contact) | hit y | power | kill |
  |---|---|---|---|---|---|---|---|
  | outside × Medium | 0.844 | 0.50 | 0 % | 0.270 | 14.55 | 120.5 | 46.3 |
  | opposite × Medium | 0.841 | 0.50 | 0 % | 0.292 | 14.63 | 123.6 | 44.4 |
  | pipe × Medium | 0.844 | 0.50 | 0.5 % | 0.283 | 14.57 | 123.4 | 40.5 |
  | middle × Quick | 0.722 | 0.43 | 4.5 % | 0.257 | 14.34 | 125.7 | 66.9 |
  | outside × High | 0.967 | 0.66 | 34 % | 0.363 | 17.10 | 132.9 | 52.1 |
  | legacy (fall-back) | 0.990 | 0.71 | 44 % | 0.340 | 16.95 | 131.6 | 70.4 |
- **Why (BotBrain jump numbers):** a standing full-charge jump needs **Jump.ChargeTime 0.5 + apex 0.465 = 0.965 s** from the start of its
  charge to its apex (reach 19.0); half charge 0.667 s (reach 16.0); running full 0.991 s (reach 20.8). A Medium set reaches its point
  0.8 s after the touch, so a hitter that starts at the touch can only half-charge, and meets the ball just after it falls through the
  target height, with 0.27 s of spike charge (0.68 of a full spike). Also, the target itself (`BotBrain.setHitY()` = 15.32, a half-charge
  standing jump's hand 0.3 s up) is a low, part-charged contact even when everything is on time. High (1.05 s) and legacy sets leave time
  for the chain, so they hit at ~17.1 with ~132 power.
- **The fix is the human's 1:25 PM binding rule** (the call is made before the setter's touch and the called hitter starts its approach
  timed to the called tempo). It is last in the order line today (pin slide → capped fall-back → setter-call rule). At MaxSpeed 56 the slide
  rarely fires, so the order costs little to change.
- **Proposed:**
  1. Next lane B unit = the setter-call rule. At the set plan (chooseSet), the called hitter gets its attack plan on the **planned** set path
     (the TempoPlan's look + charge from `setContact`, through `TouchMath.buildSet`), so its jump charge and run-up start before the set
     touch. After the touch it re-plans on the real set and keeps that timing when it still meets the ball (rows: run / charge starts
     before the set contact at every tempo; a re-call after a bad pass re-times within one plan step; the other team's read is unchanged
     before the touch, VisibleStateGuard).
  2. The tempo target height becomes the hitter's full spike: a full-charge jump's hand at `Spike.ChargeTime` after take-off (standing
     6 + rise(c 1, 0.4) = **18.8**, instead of 15.32). The tempo reach table (which pins are reachable at which tempo at MaxSpeed 56) is
     re-measured at the new height and reported.
  3. Then the pin slide / capped fall-back, only if the re-measure still needs them. Flag `Bot.SetByTempo` stays 0 until A-108's rule
     passes.

### Q-073 — T-134: should other players see your B practice ball? (Coder A, Nov 30)
T-134 is built with the practice ball **living only on its owner's client**. The game has one server ball, and TouchService, BallService,
BotService and BallRenderer all assume one ball. Being client-only gives "never the match ball, never scores, nobody else or a bot can touch
it" structurally: the server never sees it, so there is no remote to spoof. The cost is that **other players don't see your practice ball or
your hold pose**. They see you jump / set / spike at nothing (your pose events still play).
**Proposed answer:** keep it client-only. If the human wants others to see it, a part 2 adds a draw-only relay: the owner's client sends
its practice paths (rate-limited, type-checked); the server rebroadcasts them to the others, who draw a second ball part they can't touch.
No server physics, no touches, no score. That is about one more unit. I continue on the queue meanwhile.

### Q-074 — T-135: "Float / Drag" and "Curve" are one knob in our ball model; and the far-corner note isn't the flight (Coder A, Nov 30)
1. **One knob.** Every touch kind's flight is gravity x GravityScale plus **one linear air drag** (Trajectory, T-016). That single drag
   number both slows the ball ("float") and bends the path down late ("curve"); there is no second number. So the editor's simple panel
   has **Speed / Drop / Curve (air drag)** for Spike and Set, and **Distance / Arc / Drop / Curve** for Receive (spike and charged set
   fly along the look, so they have no Arc / Distance; the receive is solved to a height + distance, so it has no Speed).
   **Proposed answer:** keep one "Curve (air drag)" slider. If the human wants a separate late "dip" (a topspin-like extra downward pull
   late in the flight), that is a new physics term (e.g. a vertical-only drag or a time-growing gravity) and a GDD change; say so and I
   add it as its own task with the sim hash report.
2. **Far corners (tester: "it moves unnaturally").** `tools/corner_spike` + a spec row: a spike to the far corner flies the **same**
   flight as a straight spike at the same pitch (same time, same distance, same 73-82 % of its horizontal speed left at the landing, the
   same 30-33° descent) and **never leaves its vertical plane** (0 sideways). Aimed to land 2 studs inside the far line: deep middle
   T 0.533 s / 63.0 studs, deep corner T 0.596 s / 69.1 studs, 71 % vs 68 % speed left. So the flight maths has no corner bug.
   **Proposed answer:** the odd look is on the client (prediction vs the server path, the R-072 catch-up, or the camera seeing a fast
   ball cross at an angle). I run a Studio row in slice 2 (corner spike at lag 0 and 0.1: the drawn ball vs the server path per frame)
   and report; a fix comes as its own R/T if it shows a jump.

### Q-075 — T-131: who serves first in set 2? (Coder C, 2026-11-30 22:00 PST)
- **Context:** T-131 names set 1 (the toss) and set 3 ("the team that didn't serve first in set 1"), not set 2.
- **Proposed (built in slice 1, `Rules.firstServer`):** set 2 = the other team too (FIVB alternation), so in a best of 3 the team that
  received first in set 1 serves first in sets 2 and 3. One line to change if the human wants e.g. "the loser of the last set serves".
- **Also:** T-131 slice 2 (live) needs humans off the fixed side A (BotService `HUMAN_TEAM` / the human view's `side = -1`,
  PracticeService's side-A serve spot, ReplayService's "humans play on side A"). That is BotService code outside the planner calls;
  I plan to do it in slice 2 unless B or the Architect objects.

### Q-076 — T-136 part 2: the called spot's depth, and the hook part 1 calls (Coder B, 2026-11-30 22:55 PST)
- **Depth ("the normal attack depth for that tempo"):** built as Quick = the middle quick's `Formations.MiddleNetDistance` (4 studs off
  the net), Medium / High = the pins' `Formations.PinNetDistance` (7). Lateral clamped to the pins' line, `|Z| <= Court.halfWidth -
  Bot.PinInset` (where pin sets already sit; a set nearer the sideline drifted over the antenna, T-083). The fall-backs keep the
  called spot (only the tempo changes). **Proposed answer:** keep; one function (`SetCall.depth`) if the human wants a per-tempo depth.
- **Fall-back order** ("nearest feasible tempo"; Medium has two neighbours): slower first, as T-096's fall-backs. Quick → Medium →
  High, Medium → High → Quick, High → Medium → Quick. No tempo reaches → the setter makes its own choice and the note is
  `Called X → no set`. **Proposed answer:** keep.
- **For A (part 1):** the server's call state hands the bots the call with `BotService:SetCall(team, { caller = userId, tempo })`
  (`nil` clears it: set touch, dead ball, side-out are part 1's rules). The bot setter's result comes back on `BotService.CallSet`
  (`team, info`; `info.note` = "Called Quick → Medium" or nil) for the caller's team's display. `SetCall.target(side, pos, tempo)` is the
  marker's spot for a human setter, so the marker and the bot's set agree. Validation of the remote (type / rate / team / window) is
  part 1's; `SetCall.valid` checks the tempo string.

### Q-077 — T-132 slice 2: how the auto-position teleport behaves (Coder C, 2026-11-30 23:10 PST)
- **Context:** slice 1 (pure spot table, rotation, role locks, owner `rolelock` command, roster honouring locks) is in. Slice 2 moves the
  bodies. T-132 says "teleported … short fade … a player can move freely once the serve is tossed".
- **Proposed (slice 2, unless told otherwise):**
  1. **When:** at every rally start (= before every serve, so also at a set start after the swap), after the roster / swap, when
     `Match.AutoPositions` is on and Bots mode runs. Humans: `PracticeService:Place` at `AutoPositions.slotSpot` (the human server already
     gets the serve spot from GiveServe). Bots: their body is put on the same spot at rest (no fling), then their existing `base` task walks
     them to BotBrain.startSpots (the receive W / serving formation) as today. **B** decides later whether the bots' start formation should
     *be* the auto spots (T-132's "bots read the same spot table"; sim hash may change) — slice 2 changes no planner code and no sim hash.
  2. **Fade:** a client-side black fade (`Match.FadeTime` 0.25 s in TuneList) on a `NetAutoPosition` event to the moved players only; the
     server move is instant at the fade's middle-less start (no hold for the fade on the server, so the serve timing is unchanged).
  3. **Hold until the toss:** players are **not** frozen; they are placed and may walk at once (a frozen character needs the input lock path
     and adds a new state with exits). If the human wants a hold, it is a later slice: a server-side `canMove` gate released at the toss.
  4. **Libero:** may serve (FIVB allows one rotation); no special rule. A locked libero replaces the back-row middle bot (slot swap at the
     rally start, the bot middle respawns in the other middle slot: the existing reconcileRoster path).
