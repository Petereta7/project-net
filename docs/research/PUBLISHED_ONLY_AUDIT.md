# Published-only bugs: code audit (T-268)

**Human, 8:0x PM PST Dec 8:** "test everything so that it doesnt mess up in the published game threre could be more bugs we dont know about like blocks sets ball phasing ball hitbox and whatnot".

**How this was made:** four read-only Fable agents read the code end to end on main 86b6fb8, one area each:
- touch judging;
- ball flight and drawing;
- the body, movement and bots;
- blocks, the net, sets, Stillpoint and match flow.

Nothing was run in Studio.
- "Confirmed" means the code path was read end to end.
- "Offline" means a scratch Lune script drove the real shared modules.
- "Suspected" means not yet traced end to end.

The reason Studio hides most of these: Play Solo has about 0 ping, bots have `Bot.VirtualLatency = 0`, and the client and the server never disagree. One-way lag is written **L** below. A full spike is about 165 studs/s on the clock, so 0.2 s is about 33 studs.

Findings that several agents reported independently are merged, with each agent's numbers kept.

## Severity key

- **P1:** breaks play, or a glitch the human already reported.
- **P2:** a visible glitch that is frequent at a normal ping.
- **P3:** minor or rare.

## The human's reported bugs: likely causes

| Report | Likely cause | Item |
|---|---|---|
| "clip through the ground", the receive reach "glitches out my character" | The Receive one-shot is pinned on top of the already-shifted step-shuffle body, so `pinFeet` drops the Root by the hip height. Offline: Root −0.50 → −1.88 in one frame, ankles 1.0–1.5 studs under the floor, ball 2–4 studs to the side. **Not lag-dependent** (`Rigid = 1` since Dec 7); no row samples a one-shot. | B1 |
| "pushed back sometimes" | (a) A Stillpoint freeze anchors every non-hitter at the server's stale copy, so they snap back about 4–5 studs when sprinting at 150 ms. (b) The drawn body sits up to 3 studs off the root after a latched shuffle plan, then steps back over 0.35 s. | B2, B6 |
| bot spikes "dont even do the full animation" | The remote swing starts at arrival with only a 0.04 s landing margin, the velocity smoothing over-predicts touchdown by about 0.05 s, the hit-stop isn't budgeted, and the landing edge replaces the shot unconditionally. With jitter or a 150–250 ms stall, 0.183 s → 0.083 s of swing are left, which is before the contact key. Also the bot's NetPose stays `SpikeCharge` after its spike. | B3, B4 |
| "ball phasing" | A dug ball lands and thumps, then pops back up. A blocked spike lands, then teleports back through the net. Rejected or catch-up balls lerp through the net. Hit tests run on the catch-up ball. | F1, F2, F5, T1 |
| "ball hitbox" | Hit tests on the catch-up offset ball. First arrival wins, not first in game time. Net / tape / antenna events have no grace. `LandingGrace` (0.15 s) is shorter than `MaxRewind` (0.25 s). A receive just after landing is `not_grounded`. | T1–T5 |
| blocks | A human block is found only by the late server resolve: everyone sees the spike pass, then it jumps back. A dig in that window cancels a valid block. | K1 |

## B. Body, movement, bots (lane A: BodyAnimator / pose; lane B: bot pose)

- **B1 (P1, offline-confirmed, not lag): the Receive shot drops the pelvis into the floor.**
  - Where: `BodyAnimator.luau:871` (`from = st.output`), `:877-889` (pin from the shifted pose), `:2079-2108` (footwork and body layers applied again on the sampled shot), `:2978`; `PoseMath.luau:1761` (`need = -v.Y` when an ankle is beyond reach); `FloorGuard` runs only for Run / JumpCharge (`:3008-3011`).
  - Fix: take `@from` and the pin from a layer-free pose (drift is already removed from `st.output`), or skip the pin while `rcFeet` / `rcBody` / `rcHigh` are live. Clamp `pinFeet`'s drop to the joint cap. Add a RigidDrive row that samples the Receive shot (the 1 s lead, ball 1.5 / 2 / 3 / 4 studs to each side). The scratch harness is in the Architect's scratchpad (`RigidDriveShot.luau`).
- **B2 (P1, confirmed, lag): the Stillpoint freeze anchors non-hitters at the server's stale copy.**
  - Where: `TechniqueService.luau:153-168` (`holdRoots`), `:174-180` (only the hitter is corrected), `:286-325` (release: server velocity, then `SetNetworkOwner`).
  - Fix: hold each human at their newest RootReport (`RootReportService:Latest`), as `anchorHitter` already does, or don't anchor non-hitters on the server.
- **B3 (P1, code-confirmed; magnitudes from a sim): no timing margin on the remote bot spike swing.**
  - Where: `BodyAnimator.luau:3180-3189`, `:751-808`, `:722-731`, `:2489-2497`; `BotLocomotion.luau:199-212`; `BotInterp.luau:47-49,64-66`; `Config.luau:1955, 2326-2327`.
  - Fix: replicate the swing with its touch time and the server's planned landing time (`air.landAt`), fit from those, budget the hit-stop, and let SpikeLanding wait for the unfold key.
- **B4 (P2, confirmed, not lag): a bot's NetPose stays `SpikeCharge` after its spike.**
  - Where: `BotPose.luau:54-60`; `BotDriver.luau:386-415` (only cleared on landing).
  - Fix: clear it at the bot's own Spike touch, as `receiveAt` does.
- **B5 (P2, confirmed, lag): the receive layer mixes the drawn ball clock with live time.**
  - Where: `BodyAnimator.luau:2004-2007`, `:1969`, `:1981-1986`; `ReceiveContact.luau:2295-2297`.
  - At L 0.15 the plan believes it has 0.15 s more than it does, so a foot is still in the air at the touch.
  - Fix: convert with the current draw delay (`tc - GameClock.now()`).
- **B6 (P3, suspected): the shuffle plan is latched once**, so the body overshoots up to `Travel` 3.0 studs and steps back over `CatchUp` 0.35 s (`ReceiveContact.luau:2295`, `Config.luau:2142`).
- **B7 (P3, suspected): the HighReceive cap fallback can return an unpinned pose** (`HighReceive.luau:652-666`), with soles under the floor. This is A's a31be9d path.
- **B8 (P3, suspected): remote humans.**
  - Airborne comes from `Humanoid:GetState()` (`BodyAnimator.luau:507-508`), so one flickered frame starts a Landing over a Spike.
  - NetPose is sent at 10 Hz (`Config.luau:2307`), so a short `SpikeCharge` can be missed.

## F. Ball flight and drawing (lane C: BallRenderer; lane B: BallService)

- **F1 (P1, confirmed): a remote dig or receive lands on screen, thumps, then pops back up.**
  - Where: `BallRenderer.luau:1250-1255` (`drawDelay = 0` after our own touch), `:548-607`, `:1023-1040`; `BallTimebase.echo` / `adopt`.
  - Fix: no dead ball or landing feedback until `landTime + min(estimated lateness, LandingGrace)`; hold the ball silently at contact. Regrow the draw delay quickly once the ball leaves our reach.
- **F2 (P1, confirmed): a blocked spike is shown landing, then teleports back to the net, through it.**
  - Where: `BallRenderer.luau:533` (`drawnPos` only `inFlight`), `:649-653`, `:555`, `:1005`; `BallService.luau:267,309`; `TouchService.luau:1048,1075`.
  - Fix: run the BlockReveal from the landed or dead position too; gate landing feedback as in F1.
- **F5 (P2, confirmed): catch-ups.**
  - (a) The drawn clock steps back; the ball overshoots the toucher, then is pulled back.
  - (b) Within about 18 studs there is no delay, so a remote spike appears lateness × 165 studs/s down its path, drawn as a 0.1 s chord through anything in between.
  - Where: `BallRenderer.luau:568-607`, `:1005-1016`.
  - Fix: follow the new path from p0 on a faster clock (as BlockReveal does), not a position chord.
- **F6 (P2, confirmed): a rejected or timed-out prediction blends in a straight line through the net** (`BallRenderer.luau:657-672,1005`).
  - Fix: when the net plane lies between the two positions, fade-snap or route the blend over the tape.
- **F7 (P3): frame-rate dependence.**
  - `Ball.SideCatchupFrames = 2` is counted in frames: 67 ms at 30 fps, 14 ms at 144.
  - The `BallTimebase.near` margin assumes 1/30 s frames, which breaks below about 22 fps (`BallRenderer.luau:401-411, 1007-1016`).

## T. Touch judging (lane B: TouchService / BallService / Config; lane C: the client sweep)

- **T1 (P1, confirmed): client hit tests and predictions run on the catch-up ball, not the real path.**
  - Where: `BallRenderer.luau:593-610,990-1012,1058,1097-1101,1249-1254`; `ActionController.luau:328-356,383-393,959-985`.
  - Scenario: a quick set to a hitter 8 studs away at L 0.06 gives a 9.6-stud offset; B's buffered spike fires on the drawn ball and is rejected `out_of_range`. The same happens to blocks against a late spike.
  - Fix: while an offset or reveal is active, sweep the analytic path on the real clock (or suppress auto and buffered fires until the offset is under 1 stud), and carry the remaining offset in `Predict`.
- **T2 (P1, confirmed): net / tape / antenna events are final at once, with no lag grace.**
  - Where: `BallService.luau:436-499`; `TouchMath.luau:1572-1580` (`stale` / `no_ball`).
  - A touch made before the net on the player's screen is refused, and an antenna fault has already scored.
  - Fix: keep the pre-event path live for a grace up to `MaxRewind`, and let a touch with `t` < the event time undo it, the way landing finality waits.
- **T3 (P1, confirmed): `LandingGrace` 0.15 < `MaxRewind` 0.25** (`Config.luau:1051,1058`; `BallSim.luau:74-75`; `BallService.luau:500-506`).
  - A last-instant dig at about 250 ms ping is `no_ball`.
  - Fix: `LandingGrace = MaxRewind`, or the per-player delay estimate. The client's landing bounce waits the same grace (F1).
- **T4 (P1, confirmed; needs a ruling): first arrival wins, not first in game time.**
  - Where: `TouchMath.luau:1572-1580`; `TouchService.luau:460-489`; `Bot.VirtualLatency = 0`.
  - Bots and low-ping players win every contest by up to the other's one-way lag.
- **T5 (P2, path confirmed): a receive right after landing is rejected `not_grounded`.**
  - The server reads its own Humanoid state (`TouchService.luau:626-628, 355-373, 395-425`).
  - Fix: use the stamped RootReport `airborne` flag at `t` (as BlockResolve does), or a height ray on the claimed root.
- **T6 (P3): smaller items.**
  - The root is sent at frame end but `clientTime` at the interpolated entry (0.8 studs sprinting at 30 fps).
  - A legal own re-touch after a client-requested block gets `stale` (`issuedAt` should be `t0` for the toucher's own path).
  - The body sweep holds the newest report past `t + HitSweepTime` (`HistoryStamp.luau:403-405`); harmless.

## K. Blocks, Stillpoint, sets, match flow (lanes B and C)

- **K1 (P1, mechanism confirmed): a human block counts only through the late server resolve.**
  - Where: `TouchService.luau:937-959,1062-1081`; `BlockResolve.luau:300-308`; `BallService` `SetLateResolvedBlock`.
  - Everyone sees the spike pass the hands and land; about 0.2 s later it jumps back. A dig in that window drops the watch, so the block never counts.
  - Fix: on a remote spike's arrival, the blocker's client runs `BlockResolve` over its own root history for `[t0, now]` and predicts the block at once. On the server, hold a dig behind a pending human block window (up to `MaxRewind`).
- **K2 (P1, confirmed): a human server who leaves or goes AFK stalls the match.**
  - Where: `BotService.luau:1181-1199, 2771-2783, 2900-2928`; `ServeService.luau:353`.
  - There is no serve clock (ARCHITECTURE §4 names an 8 s one).
  - Fix: add a serve clock; on timeout, on the holder leaving, or on `GiveServe` returning false, the serve goes to a mate.
- **K3 (P1, confirmed): the Stillpoint pick deadline ignores the hitter's uplink.**
  - Where: `TechniqueService.luau:586-638`; `StillpointController.luau:216, 236-262`.
  - At L 0.12 the map is usable for about 1.76 s, and a click with 0.1 s left is refused.
  - Fix: the server waits min(delay estimate, `MaxRewind`) for a pick stamped before `untilT`, or the client countdown ends early by the measured uplink.
- **K4 (P2, confirmed): at a Stillpoint timeout, input and the clock thaw before the body.**
  - Where: `FreezeMirror.luau:62-68` (time-based); `GameClock` `Changed` waits for the attribute; `InputController.luau:211-221`; `CharacterController.luau:695`.
  - Fix: one thaw signal for input, movement and the un-anchor. T-266 builds on that same signal.
- **K5 (P3, confirmed): a player not on the roster yet can touch the ball** (`BotService.luau:888-895`; `TouchService.luau:1488`). Fix: refuse touches from `TeamOfPlayer == nil` while a match runs.
- **K6 (P3, confirmed): a set call that arrives after the set stays armed for the next possession** (`SetCallService` / `SetCallRules`). Fix: stamp calls with `clientTime`; drop the ones judged after the set.

## Checked and found sound

- **Clocks:** request times use `GameClock` / `GetServerTimeNow` on both sides.
- **Hitbox root:** the hitbox is built on the reported root.
- **Ball updates:** they go through one reliable remote, in order.
- **Ball maths:** the ball's position is a pure function of `t`, so clock skew cancels; server collisions are analytic; `DeadBall` uses fixed sub-steps.
- **Root writes:** RootReportService, PlayerStateService and CollisionService never write a player's root.
- **Sets:** the prediction and the server use the same builder.
- **Scoring, rotation and side swap:** each has a single server writer.
- **Stillpoint:** the ball's path at the unfreeze agrees between client and server.
