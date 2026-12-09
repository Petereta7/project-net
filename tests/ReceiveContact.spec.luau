--!strict
-- T-202 part 1 (Coder A): the receive-contact maths (shared/ReceiveContact; RECEIVE_CONTACT.md §4.2). Pure, not wired
-- yet (part 2 = BodyAnimator: zone keys, platform IK on the forearms, contact key on time, recoil after the IK). Client
-- presentation only: the hash doesn't move.
-- Rows:
--   1. the sweet spot is BallPhysicsEditor.RootOffset.Receive's point (Forward ahead, Up above) and turns with the root;
--   2. predict: straight / lob / spiked balls at 30 / 60 / 144 fps frame starts: tc within 1 ms of the true closest
--      approach (a dense brute force), pc on the path; a given box-skin entry wins, earlier or later (R-207), unless it
--      is outside [now, now + Horizon]; a ball that never comes within PredictRadius gives nil;
--   3. the pc spring: a fresh state starts at its goal; a 5-stud step closes without overshoot, never faster than MaxSpeed
--      (movement <= MaxSpeed x dt every frame at 30 / 60 / 144), within 0.4 s; a goal jump > Repick flags a re-pick,
--      <= Repick doesn't; dt 0 holds;
--   4. the reach budget, on >= 405 contact points across the receive box (the box skin at 1x, the ball's radius out,
--      plus a dense interior grid): the layers fill in order (each later one only after the earlier is full), each
--      within its cap, shares + miss = the reach; the cheat never exceeds CheatMax; wherever the budget covers the
--      reach the miss is 0; the coverage is printed;
--   5. zone weights: nine weights in [0, 1] summing to 1 over a grid; WaistCentre alone at the sweet spot height /
--      centre; the four corners alone at the extremes; the right side weight never falls as the side grows;
--   6. zone re-pick blend: `from` at 0, `to` at Inertia, sums 1 between;
--   7. hip rate limit: <= HipSpeed x dt per frame, lands on the goal;
--   8. platform IK weight: 0 until tc - IkLead, full at tc - IkFull and held through tc + one frame (30 / 60 / 144),
--      0 by tc + frame + IkRelease, rising then falling;
--   9. spine lean: <= MaxLean, 0 before tc - LeanLead, by the spine's share;
--  10. step limit: <= FrameCap x 60 x dt (A-229: 720 deg/s) at 30 / 60 / 144; 6 at 60 fps, 12 in the last LastWindow (24 at 30);
--  11. platform: n bisects -vIn and vOut; within 20 deg of the outgoing path for every receive turn <= 40 deg; a dig tips
--      it up by DigBias; the target sits on the ball's surface; the platform never sits past the ball from the body;
--  12. forearmPoint: Proximal up each forearm from the wrist, midway between the arms (not the hands);
--  13. cheat (R-206, seconds): at 30 / 60 / 144 fps frame starts, on the first frame with t >= tc a 0.3-stud gap has
--      <= 0.1 left; the ease at tc - CheatLead / 2 is 0.5 (+- one frame's share on the frame grid); nothing before
--      tc - CheatLead; a bigger gap is capped at CheatMax with the vertical part first;
--  14. decay after the touch (R-206, seconds): at 30 / 60 / 144 the sideways part is 0 by since = SideTime and the along
--      part at since = 0.1 s is 0.85 ^ 6 (+- 1e-6) at all three;
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m1) budget takes the hips before the lunge: row 4 fails.
--   (m2) spring without the speed cap: row 3 fails.
--   (m3) ikWeight holds only to tc (no frame): row 8 fails.
--   (m4) forearmPoint on the wrists (proximal ignored): row 12 fails.
--   (m5) cheat without the vertical preference (uniform scale): row 13 fails.
--   (m6) platform without the body-side clamp: row 11 fails.
--   (m7) the dig bias tipping down: row 11 fails.
--   (m8) predict ignores the entry time: row 2 fails.
-- T-202 part 2a (the wiring's pure pieces; ArmReach.solvePlatform, ReceiveContact.frame / gate / passDir / limitAngles):
--  15. passDir: unit, along the facing, rising atan(PassRise); gate: 1 within the whole budget, 0 at PredictRadius and
--      past it, never rising with the miss, 0 for NaN / inf;
--  16. limitAngles: every angle within cap of the last frame's, a nil last frame passes the solve through, a held target
--      is reached;
--  17. frame on a drawn path at 30 / 60 / 144 fps: weight 0 before tc - IkLead, 1 from tc - IkFull through tc + one
--      frame, 0 by tc + frame + IkRelease even though the ball passes untouched (the contact is kept, not re-predicted at
--      "now"); the target sits on the smoothed ball's surface (radius along -n); a ball first seen already leaving and a
--      ball past PredictRadius give nil;
--  18. the forearm platform on >= 405 contact points round the sweet spot (a 13 x 9 x 5 grid, Stance pose, T062 rig):
--      wherever the arms can put the platform point on the target (a 6-pass solve's miss <= 0.05) the wired Passes (5) solve
--      lands it within 0.15 stud; the platform point, not the hands, is what lands; coverage is printed;
--  19. on time at 30 / 60 / 144 fps: 27 balls through the reachable grid, driven frame by frame as BodyAnimator does
--      (frame -> solvePlatform warm-started -> limitAngles by stepLimit -> apply at w): on the contact frame the platform
--      point is within 0.15 of the target at weight 1, and no arm angle moved more than FrameCap in a frame;
--  20. the wiring (source): BodyAnimator runs the receive layer from the drawn path at the drawn ball's server time
--      (GetBallTimes), skips it on EvaluationThrottled, solves the platform before applying the arms, keeps the target
--      through the touch, the replay passes its recorded path (part 2c; was "no path"), and Anim.ReceiveContact.On is
--      listed in TuneList.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m9) solvePlatform aims the hands at the target (no platform offset): rows 18 and 19 fail.
--   (m10) limitAngles uncapped: row 16 fails.
--   (m11) frame re-predicts a passed ball at "now" (no kept contact): row 17 fails.
--   (m12) frame without the reach gate: row 17 fails (the far ball).
--   (m13) BodyAnimator without the EvaluationThrottled skip: row 20 fails.
-- R-207 / R-206 (Coder A):
--  21. a flat ball whose closest approach to the sweet spot lies outside TouchMath's receive box (the server's sweep:
--      receiveSweepFraction, ball radius, no tolerance) and whose box entry comes later: with the entry given, tc = the
--      entry at 30 / 60 / 144 fps frame starts (the pose lands on the touch, not before it).
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m14) predict back to `entryT < tc` (an entry wins only when earlier): rows 2 and 21 fail.
--   (m15) decay reads its argument as a frame count (AlongDecay ^ since, sideways over 3): row 14 fails.
--   (m16) cheat full only at tc + CheatLead (the ease window one lead late): row 13 fails.
--   (m17) cheat without the ease (full from tc - CheatLead): row 13 fails (0.5 midway).
-- T-202 part 2b + R-205 (Coder A): row 4 is now the per-axis budget (each axis's layers in order within their caps,
-- toward the ball, the cheat vector <= CheatMax, miss = what's left; zero-miss coverage printed per box face), row 15's
-- whole budget is the sideways axis (+ ArmSide). The body layer (ReceiveContact.body):
--  22. w 0 returns the pose itself; a full lunge asked for after a still body moves the hips <= HipSpeed x dt at
--      30 / 60 / 144; the Right zone keys are the mirrored Left ones;
--  23. at full weight over 135 contacts (side +-5.3, up +-1.8, fore / aft +-2.5): both legs land on their points (<=
--      0.03, R-023's sole tolerance) with the soles at the stance height, the far foot slides <= SlideMax, the hips never
--      rise and drop <= DropMax, go toward the ball with the near foot on the ball's side, the shoulders move toward the
--      ball with the inside one lower, 15-35 deg on a full waist-height lunge;
--  24. realised reach on 243 box points (ball centre at the touch; body layer + budget lean + the platform solve vs
--      arms only): more of the box within 0.15, the mean gap down >= 30 %, almost never further (printed);
--  25. frame by frame at 30 / 60 / 144 (3 passing balls, as BodyAnimator: release over BodyRelease when the prediction
--      ends, the layer runs on until the stepping leg caught up): hips <= HipSpeed, Root / Waist <= FrameCap a frame,
--      A-219: every leg joint's whole turn <= LegRate 720 deg/s (24 / 12 / 5 a frame), released to nothing inside the run;
--  26. the wiring (source): body layer -> lean (by the budget's spine share) -> platform solve; the touch holds and
--      releases it over BodyRelease; the new knobs are listed in TuneList.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m18) no far-leg spread limit (LegFlat ignored): rows 23, 24 and 25 fail.
--   (m19) Right zone keys not mirrored: rows 22 and 23 fail.
--   (m20) no hip speed cap: row 22 fails.
--   (m21) no stepping-leg step limit: row 25 fails.
--   (m22) after the closest approach the gate reads the receding ball's miss (not the kept contact's): row 25 fails.
-- Q-147 (Coder A): the part 2b Studio session's balls offline:
--  27. the 10 Studio balls (left / centre / right x low / waist / high + a wide right ball at 3.8), driven frame by frame
--      at 30 / 60 / 144 (frame -> body -> lean -> solvePlatform): centre balls move the hips <= 0.02 sideways and keep
--      both feet planted (<= 0.03); left mirrors right (root X sum <= 0.05, A-197) and both go toward the ball; at the
--      predicted contact the layer never widens the platform -> ball gap (<= platform only + 0.02, the solve's noise); a root turned 40 deg
--      (face-camera) with its balls in its own frame moves the same (<= 0.01, T-205) with the same gap (<= 0.01); balls aimed
--      off the un-turned root (the Studio harness's framing) read as a side ball (|root X| >= 0.3); a ball at the sweet
--      spot's depth and height WaistY / +0.8 / +1.6 doesn't move the hips (A-197). The high balls' hips go toward the
--      ball by >= 0.25 (low / waist 0.5): the High share trades sideways shift for height (T-205).
--  28. (T-205) the square receive body on the 10 Studio balls at 30 / 60 / 144: the chest within 10 deg of the root's
--      look, the shoulders -> platform point within 90 deg of the chest's forward, the feet never more staggered than
--      the Stance (+0.15) and a side lunge stands square (ankle depth difference <= 0.15); contacts really in the High
--      zone (7 sides x 2 heights) don't drop the hips (>= -0.02), keep the chest square and never fold further forward
--      than the Stance (A-197 "up, not down"). Prints the per-zone table.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m23) frame's budget in world axes (d = sp.pos - sweet, no VectorToObjectSpace): rows 25 and 27 fail.
--   (m24) a centre ball counts as a right one (near = Right when shift.X >= 0): row 27 fails (a foot lifts 0.35).
--   (m25, T-205) WaistLeft's Waist yaw 12 back: row 28 fails (chest 12 deg off the look).
--   (m26) the near foot steps at its own depth (not the far foot's): row 28 fails (a side lunge staggered 0.20-0.21).
--   (m27) no High-zone cap (`if false`): rows 27 and 28 fail (high-zone hips drop, arms past 90 deg).
--   (m28) the LegFlat spread from the real ankle depth (not the mean): rows 24 and 27 fail (high mirror -0.78 / +0.73).
-- T-202 part 2c, box entry for the own armed press (6:17 PM PST Dec 5 correction; Coder A):
--  29. the 10 Studio balls with a receive armed before they arrive, frame by frame at 30 / 60 / 144: the touch fires on
--      the first frame whose drawn move touches the box (the client's own test); on the frame before, the layer's tc is
--      that touch within a frame; on the touch frame the platform -> ball gap with the entry is never wider than with
--      the closest approach for the 9 in-budget balls (+0.02) and >= 0.1 narrower on >= 24 of 27; the wide 3.8 ball
--      is printed, not gated (at the entry it is ~0.7 higher, where the High share trades sideways reach for height).
--  30. entryTime vs a 0.1 ms sweep (within 2 ms) on the 10 balls at 30 / 60 / 144; none past the arm's window; `now`
--      when already in the box; nil on NaN / a negative window; the wiring reads the arm for the local player only.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m29) entryTime returns the chord's end (no fraction): rows 29 and 30 fail.
--   (m30) frame drops entryT (predict without it): row 29 fails (tc 0.017-0.019 s off the touch on 17 ball-fps pairs).
-- T-202 part 2c item 6, the contact key on time (Coder A):
--  31. the 10 Studio balls with a receive armed before they arrive, frame by frame at 30 / 60 / 144: the Receive shot is
--      pre-started (prestartAt on the layer's tc) before the touch frame; its contact key lands within one frame of the
--      touch (today's touch start puts it 0.05 s after); the shot clock is never negative on a drawn frame; the touch
--      keeps the shot (keepPrestart). Prints the key - touch per ball at 60.
--  32. prestartAt / keepPrestart tables (nil tc / NaN / a passed contact / not yet due / due / a late arm one frame in at
--      30 / 60 / 144; keep inside / outside PrestartKeep, nil) and the wiring: the own armed press only, the touch keeps the
--      shot (no restart), the pre-start arms no hold and no reach hit (the touch does, from the touch).
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m31) no pre-start (prestartAt returns nil: the touch starts the shot, key +0.05): row 31 fails on all 30 ball-fps pairs.
--   (m32) keepPrestart ignores PrestartKeep (any pre-started shot is kept): row 32 fails.
-- T-202 part 2c item 7, the draw-only ball cheat wired (Coder A):
--  33. the 10 Studio balls with a receive armed before they arrive, frame by frame at 30 / 60 / 144 in the renderer's
--      order (the ball is drawn with the ask the body published on the frame before; then the touch swaps the path and
--      redraws in the same frame): nothing drawn off the path before tc - CheatLead - one frame; on the touch frame the
--      nudge closes the body's gap (<= 0.1 left of what CheatMax covers) and is still there after the path swap; never
--      above CheatMax; after the touch it never grows, its sideways part is gone by SideTime, and it is exactly zero
--      from Ball.ReconcileTime on (the ball is on its real path: same landing point). Prints gap / nudge per ball at 60.
--  34. the nudge's other exits: a path whose next bounce is 0.03 s away is back on it by then; a ball that passes
--      untouched is released after tc + one frame and is zero within ReconcileTime; an ask for another path draws
--      nothing; a landed ball draws nothing; a cleared / NaN ask; asksNudge and firstAsk tables.
--  35. the wiring (source): BallRenderer never reads the ball part's position (hit tests, offsets, the freeze hold and
--      GetBallPosition read pathPos; only the part's CFrame carries the nudge); BodyAnimator asks once a frame with the
--      earliest contact; a replay passes its recorded path (part 2c) but never asks the live BallRenderer.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m33) no cheat (nudgeStep adds no cheat): rows 33 (24 of 30 ball-fps pairs; the centre balls' gaps are under
--         0.1) and 34 fail.
--   (m34) settle without the fade (decay, then a snap to zero at the limit): row 34 fails.
--   (m34b) settle without the limit or the fade (decay only): row 34 fails.
--   (m35) nudgeStep ignores the path's identity (a stale ask stays live): row 34 fails.
--   (m36) BallRenderer keeps the nudged position as pathPos (`pathPos = shown`): row 35 fails.
-- T-202 part 2c item 12, the bots' box entry (Coder A):
--  36. the 10 Studio balls frame by frame at 30 / 60 / 144 as a bot (entryWindow "bot" = the Horizon), our own armed press,
--      today (no entry) and a remote human (entryWindow "remote" = nil): the bot's tc is the touch within a frame and
--      its frames equal the own press's; the remote human's equal today's exactly; the bot never widens the touch-frame
--      gap on the 9 in-budget balls (+0.02) and closes it by >= 0.1 on >= 24 of 27; entryWindow tables.
--  37. the kept contact: slow balls driven frame by frame as a bot through two frames inside the box: entryTime is `now`
--      there and tc stays the entry (within a frame), while a remote human's frame aims at the later closest approach.
--  38. entryTime's "Dive" kind vs a 0.1 ms dive-box sweep (within 2 ms); the dive box's entry differs from the receive
--      box's on >= 3 ball-fps pairs; the default kind is "Receive".
--  39. the wiring (source): the step loop marks bots, a bot builds its ArmedEntry with the replicated Zone hitbox, the
--      window comes from entryWindow, the item 6 pre-start stays the own press's, and only own / bot build an entry.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05, `--select` rows 36-38):
--   (m37) entryWindow gives a remote human the Horizon: row 36 fails.
--   (m38) entryTime's Dive kind uses the receive sweep: row 38 fails.
--   (m39) entryWindow gives a bot nil (bots keep the closest approach): rows 36 and 37 fail.
-- T-202 part 2c item 10, dive contacts (Coder A):
--  40. one arm: diveSide (right, left when mirrored); platformPoint with one side = that forearm's own point (Proximal
--      up from its wrist), not the midpoint of both; solvePlatform with { side } on the DiveContact pose lands that
--      forearm point on reachable targets (a 6-pass miss <= 0.05) within 0.15 with the wired Passes, returns no angles
--      for the other arm, and the hand itself sits off the target (the forearm lands, not the hand).
--  41. diveFrame on balls falling into the dive box at 30 / 60 / 144: before the touch tc = the dive box's entry (a
--      0.1 ms sweep, within 2 ms) and the target sits on the ball's surface there along n (radius), n tipped toward
--      TouchMath.diveVelocity's pop; weight full on the touch frame; then the ball swaps to TouchMath.buildDive's
--      outgoing path (which starts inside the box): tc and the target stay latched, the weight is 0 by tc + frame +
--      IkRelease and the dive is done (nil) on every later frame; a new key predicts again; a ball that misses the box
--      gives nil.
--  42. frame-driven at 30 / 60 / 144 as BodyAnimator does (diveFrame -> one-arm solvePlatform warm-started ->
--      limitAngles by stepLimit -> apply at w) on the DiveContact pose: on the touch frame the reaching forearm point
--      is within 0.15 of the target on every ball whose target the arm reaches, no angle moved more than FrameCap a
--      frame, the other arm never moves; a mirrored dive reaches with the left arm.
--  43. the wiring (source): the Dive hold runs diveReach after armReach with the diver's hitbox (own / bot Zone / 1),
--      keyed on the dive shot, the side from diveSide, the one-arm solve step-limited, throttled frames reuse the
--      solve, leaving the hold clears it, and the state is in the checkpoint list.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05, `--select` rows 40-42):
--   (m40) diveFrame without the latch (re-predicts after tc): rows 41 and 42 fail.
--   (m41) platformPoint ignores `sides` (both arms' midpoint): rows 40 and 42 fail.
--   (m42) diveFrame aims at the receive box's entry: rows 41 and 42 fail.
-- T-202 part 2c, the replay path (Coder A, 2026-12-06): replay rigs get the layer from the recorded path
--  44. a recorded round (ReplayTrack at 60 fps, the path fired after frame 1's sample), stepped as replayFrame does
--      (ReplayView.drawnPath at the frame's gameT, frame at that gameT): frame 1 has no path (the old ball); from frame 2
--      every frame equals the live layer on the same path at the same time (w, tc, target, zones' weight), the touch
--      frame has full weight with the target on the ball's surface; after landing no path, no layer. A checkpoint
--      (AnimCheckpoint.capture of `rc`) taken mid-approach and restored replays the rest exactly (seek = play).
--  45. the wiring (source): replayFrame hands stepCharacter `{ traj = pathAt(k), t = f.gameT }`; a replay rig never
--      takes the EvaluationThrottled skip (source kind "live" only), so a restored checkpoint equals play;
--      ReplayController passes ReplayView.drawnPath at the frame's gameT.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-06):
--   (m43) replayFrame passes no path: row 45 fails (and row 20).
--   (m44) throttled() without the replay exception: row 45 fails.
--   (m45) drawnPath reads the next frame's path (pathAt[k + 1]): row 44 fails (frame 1 shows the old ball), and ReplayView.spec's
--         rewound-path ball row.
--   (m46) drawnPath keeps the path after landing: row 44 fails, and ReplayView.spec's drawnPath row.
--   (m47) T-208 item 4: every shuffle step starting at time 0 (the feet slide together, no planted foot): row 46 "one foot in
--        the air at a time" fails (d 3.2, lead 0.6 @ 30 fps, t 0.033). Hand-run 2026-12-06, reverted.
--   46. T-208 item 4 (part C, not wired): footwork(d, lead) picks none / one step / step-shuffle by distance and time;
--       footworkAt at 30 / 60 / 144: the planted foot never moves, one foot in the air at a time, the feet's gap stays
--       within [narrow, wide] of NominalStance (A-212: never cross), the hips (the feet's mean) end `travel` out (<= Travel) and move <= HipSpeed, the feet are still
--       from lead - StepStop, and the step back ends at the stance.
-- R-212 (Coder A, 2026-12-06): the pre-started Receive shot's exit when its touch never comes
--  47. prestartState at -3 ... +3 frames around preTc + PrestartKeep at 30 / 60 / 144: keep up to the bound, drop on the
--      first frame past it (the switch time differs by at most one frame across the rates); disarmed -> drop on that
--      frame; a new trajectory -> drop; nil / NaN -> drop; keepPrestart and prestartState agree on the late edge.
--  48. the offline drive: each Studio ball armed early at 30 / 60 / 144, pre-started as row 31; a teammate re-hits it
--      (the drawn trajectory is replaced) 0.02 s before tcLive -> the shot drops on that frame, and the step back into
--      the Stance hold (BodyAnimator's R-139 exit: holdFrom = the shown pose, QuadOut over Anim.BlendIn) moves no joint
--      more than 12 deg per 1/60 s. A re-hit 0.2 s before tcLive comes before any pre-start (the key is 0.05 s in):
--      nothing to drop.
--  49. the wiring (source): the pre-start stamps preTraj = path.traj; dropPrestart runs before the shot is sampled, reads
--      our own arm and the drawn path, and ends the shot into the hold (no hit-stop).
-- Mutations (each seen failing, then reverted; hand-run 2026-12-06):
--   (m48) prestartState never drops on the timeout (the `now > preTc + PrestartKeep` test removed): row 47 fails.
--   (m49) dropPrestart's call removed from stepCharacter: row 49 fails.
--   (m50) the drop ends the shot with no hold re-blend (holdFrom / holdSwitch kept): row 49 fails ("from what is shown").
-- T-208 part A step 1 (Coder A, 2026-12-06): the rigid platform in the receive layer (Anim.ReceiveContact.Rigid, BUILT 0)
--  50. rigidCaps: HipShift / HipBack / ForeHips / DropMax / HipUp net of the body layer's shift; used up -> 0; NaN -> 0.
--  51. row 24's 243 grid points at full weight (body layer + lean), per-hand vs rigidReceive: platform coverage printed;
--      the hand spacing and the elbows carried whole, both ankles planted (<= 0.03), the rigid shift inside the caps, skew.
--  52. the 10 Studio balls frame by frame at 30 / 60 / 144 (frame -> body -> lean -> rigidReceive at HipSpeed x dt ->
--      limitAngles -> apply at f.w): hips <= HipSpeed, ankles planted; the worst joint step per 1/60 s printed with the
--      per-hand pipeline's on the same frames (the 12 deg row is T-208 part A's, A-204 item 2: not asserted here).
--  53. the wiring (source): the flag, rigidCaps from the body's shift, the throttled hold, the let-go, warn-once.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-06):
--   (m51) rigidCaps ignoring the body's shift: row 50 fails. (m52) rigidReceive without the planted-foot guard in its
--         kept-fraction search: rows 51 and 52 fail (ankles 0.66 / 0.60). (m53) no maxMove limit: ArmReach row 16 fails.
-- R-216 (Coder A, 2026-12-06): the rigid branch's throttled frame and the joined platform's step limit
--  52.  (added) on every frame at w >= 0.5: hand spacing drift vs the stance <= 0.01, |left - right elbow| <= 1e-6, with
--       the rigid pipeline's step limit now ReceiveContact.limitPair.
--  52b. limitPair tables: (a) uniform deltas / cap not binding = limitAngles; (b) one arm's delta 2 x the other's with the
--       cap binding: both at 0.25; (c) a per-hand (split) solve toward rigidReceive's joined one at cap 3: every angle of
--       both arms closes by ONE fraction and never passes, joined at the end (the spacing itself is not linear in the
--       angles: on the 193-deg case it rises on 26 of 66 frames, so the row asserts the angles, prints the spacing);
--       (d) no prev / one arm's prev -> solved; (e) a NaN delta or cap -> no move.
--  52c. the Rigid 0 -> 1 switch after one per-hand frame, 10 Studio balls at 30 / 60 / 144: every rigid frame steps by one
--       fraction (spread <= 1e-6), never past; the shape joined at every w >= 0.5 frame; drift + rejoin frames printed.
--  52d. a skip frame's body: hipsShifted(pose, rcHip) = rigidReceive(..., rcHip, maxMove 0) to 1e-9 (the shortcut changes
--       no frame).
--  53.  (added) the skip branch comes first, has no rigidReceive / warnSkew and holds hipsShifted(pose, rcHip); the rigid
--       solve's step limit is limitPair. Row 51 prints the cost readout (rigidReceive vs solvePlatform, us per call).
-- Mutations (each seen failing, then reverted; hand-run 2026-12-06):
--   (m54) limitPair with k per arm: row 52b fails ((b)). (m55) BodyAnimator's per-side limitAngles back in the rigid
--         branch: row 53 fails. (m56) the skip shortcut removed (`if false then`): row 53 fails. (m57) per-side
--         limitAngles in row 52c's pipeline: row 52c fails (fraction spread). The same in row 52's pipeline alone does
--         NOT fail it: on the 10 balls the cap never binds unevenly once w >= 0.5 (hence row 52c).

-- T-202 part 2d (Coder A, 2026-12-06; A-207): the envelope's tc switch eases (ReceiveContact.tcEase, TcEase / TcJump)
--  54. tcEase tables: the first frame and drift <= TcJump read the raw tc; a jump eases from the old read to the new tc
--      over min(TcEase, to - now) (smoothstep, seconds), so the read is the new tc by the new tc; a jump with to <= now
--      snaps; a switch mid-ease starts from the current read (no jump); drift mid-ease moves the end; NaN clears.
--  55. the four Q-156 balls at 30 / 60 / 144, the press armed at entry - 0.17 / - 0.28: every frame's |dw| and |dbw| up to
--      the contact <= 1.5 x the largest step of the unarmed run on the same ball at that rate (measured); with TcEase 0
--      the 0.17 arming breaks that bar (the row can see the pop).
--  56. the contact frame (first frame at or past tc) at full weight (w = the gate) for a press armed at entry - 0.03 and
--      entry - one frame, and for an entry re-pick later by a 1.5-stud root step back 0.03 s before the new entry. On
--      three flat balls (20 studs/s; the Q-156 balls fall at ~43 studs/s and a step barely moves their entry) a root step
--      (the smallest of 1.0 / 1.5 / 2.0 studs each way that moves the entry >= 0.05 s) mid-approach: back (later) keeps the 1.5 x bar; forward (earlier)
--      is only asserted eased <= no ease (w has less time left to climb the ramp: Q-158); full weight at every contact.
--      Printed: each step and a flat-ball arming (tc 0.09 s earlier) with / without the ease.
--  57. replay / remote (no entryT): w and bw frame for frame identical with TcEase 0.067 and 0 on the 10 Studio balls at
--      30 / 60 / 144; the wiring: frame's two weights read tcRead, nothing else does; Config + TuneList keys.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-06):
--   (m54) no ease (tcEase returns raw): rows 54, 55 and 56 fail. (m55) E not capped by to - now: rows 54 (the cap
--         case) and 56 (the late re-pick's contact weight) fail.
-- R-218 + A-209 (Coder A, 2026-12-06): a switch is a jump in the tc's per-frame change (second difference); the drift
-- branch re-caps dur; a switch that leaves both weights unchanged snaps.
--  54 (added). a linear drift of 0.02 a frame: a switch only on frame 1 (first difference, no slope yet), read = raw by
--      at + E; the same drift with a -0.03 step on frame 10: exactly one switch, the frame after it isn't one, read = raw
--      by at + E; drift earlier mid-ease: at + dur <= to on every frame; A-209: both weights 0 (before the ramps) or 1
--      (the plateau) -> snap, w changes -> ease.
--  56 (added, A-209). the flat-ball armings: the contact frame at full weight; at -0.17 eased <= no ease (dw and dbw),
--      a readout against 1.5 x; at -0.28 printed only (the arming lands inside the new tc's ikWeight ramp, so w changes
--      and the snap can't fire; Q-160).
--  58. a moving root, unarmed: the 3 flat balls + the 10 Studio balls, the root moving along the ball's horizontal line
--      at 9.6 / 16 / 24.4 studs/s toward and away from T0 + 0.15, at 30 / 60 / 144: from 0.1 s after the move on every
--      frame |w - w(raw tc)| <= 0.02 and |bw - bw(raw tc)| <= 0.02, the contact frame at full weight; printed per rate:
--      switches per approach and the worst |dw|.
--   (m61) the first-difference test back: row 58 fails. (m62) the drift branch without the dur re-cap: row 54 (cap)
--         fails. (m63) no skip on the frame after a switch: row 54 ("not a switch") fails.
-- T-208 part A step 2 slice 1 (Coder A, 2026-12-06): the step-shuffle wired behind Rigid.
--  59. frame with Rigid 1 latches footwork(d.X, tc - t) on the contact's first frame (the same table after), the budget is
--      budget(d - travel); Rigid 0 plans nothing and budgets d; the plan clears with the contact.
--  60. backStep = min(stepTime, max(CatchUp / #back, 0.75 stride / HipSpeed)) (A-212: HipSpeed wins at Travel 3.0, CatchUp
--      with a quick HipSpeed); too little time at HipSpeed -> fewer pairs, less travel; the far foot leads home; backFrom
--      waits for the shuffle's last step.
--  61. footLayer frame by frame at 30 / 60 / 144 over the forward shuffle, the hold and the step back: the Root's X is the
--      feet's mean, <= HipSpeed, home (feet + hips) after the step back. The landing / skate are printed (61b).
--  61b (A-212, was pending Q-161). The step-close from stanceOf(Stance), 7 distances x leads 0.6 / 0.8 / 1.2 x 30 / 60 /
--      144 through the step back: every planted foot on its plant and unmoved (<= 0.05), <= StepFlat flat from its hip,
--      the hips sink <= 0.06 below the Receive keys' lowest Root Y (no fold), the ankles' gap >= the hips' width, the
--      hips = the planned travel (+-0.05) from the last plant to the hold's end, the last plant >= StepStop before.
--  63. (A-212) stanceOf(Stance) = NominalStance (0.005); narrow = the hips' width; no room -> wide = the stance; a tight
--      stance plans more pairs and stays inside its room.
--  62. the pipeline (frame -> footLayer -> body -> lean -> rigidReceive) on the 10 Studio balls + 4.5 / -5.0 / 5.5 waist:
--      a shuffle never widens the contact gap, the other balls are unchanged; the BodyAnimator wiring (source).
--   (m64) the budget on d (no travel): row 59 fails. (m65) footLayer without the hips' shift: row 61 fails. (m66)
--         backStep without the HipSpeed floor: rows 60 / 61 fail.
--   (m67, A-212) the far foot closes to 0 width (steps `wide`): rows 46 / 61b "the feet never cross" (gap 0.70), 60, 61
--         fail. (m68) the old equal strides (travel / 1.5 x 3): row 61b (hips folded to -0.51 at d 5.5), 46, 60, 61 fail.
--         Both hand-run 2026-12-06, reverted.
--  64. (T-208 item 2) the tilt: + Waist roll drops the left shoulder (FK); Rigid 1's zoneDelta has no Waist roll (pitch
--      kept), Rigid 0 keeps the keys' roll; tilt clamps at +-TiltMax, nil / NaN / straight up -> 0, phi = atan2(x, y),
--      mirrored; applyTilt w 0 / NaN -> the pose itself, yaw kept; the 13 balls through frame + body (Rigid 1) + the tilt
--      at 30 / 60 / 144: the ball-side shoulder higher on every side ball from w >= 0.5, the roll's step <= 12 deg a frame,
--      |roll| <= TiltMax; the wiring (source). Row 62 also prints the tilted pipeline's gap (the Rigid 1 path now).
--   (m69) the tilt's sign flipped: row 64 fails ("flat right -> -TiltMax"). (m70) Rigid keeps the keys' roll: row 64
--         fails ("Rigid 1: no keys' roll"). Both hand-run 2026-12-06, reverted.
--   64b. A-214 item 1: tiltRoll (s x (the normal's term + TiltSide x side), <= TiltMax, mirrored, NaN), tiltLand (the latest
--      of the commit, the shuffle's last plant, tc - IkFull), tiltShare / tiltOut, applyPelvis (lever 2, built at 0: Root +
--      Waist roll kept, feet planted), rigidCaps + step / 2 (lever 1); the 13 balls through frame -> footLayer -> body ->
--      the tilt at 30 / 60 / 144: ball-side up >= 80 % of the side term's command at contact, level (<= 0.03) while a
--      planned foot is in the air before contact, <= 12 deg a frame (the reach gate's hovering foot printed); the wiring.
--      Row 62 prints TiltSide 0 / 12 x lever 1 / + lever 2 and asserts the cross-rate bound on what BodyAnimator runs.
--   (m74) the side term's sign flipped: row 64b ("a right ball: + roll"). (m75) tiltLand without the body step: row 64b
--         ("tc - IkFull"). (m76) rigidCaps without step / 2: row 64b ("lever 1"). (m77) the normal's term not x share: row
--         64b ("the normal's term x share"). (m78) BodyAnimator without bodyStep: row 64b (source). Hand-run 2026-12-06.
--   46b. A-216 item 2 (OneStepClose 1; built at 0, Q-176): every one-step ball (NoStep < |d| <= OneStep, 12 distances x 3 leads) with the lead takes exactly one
--      step-close pair (out, close, back to the stance width), travel <= |d| - NoStep, HipSpeed, planted / never crossing /
--      still from lead - StepStop / stepped back home at 30 / 60 / 144; no lead: the lunge.
--   64c. A-216 item 3: the body layer's step lift reads the ungated ramp (body's `gate`), so no foot is in the air over the
--      last StepStop before tc on 15 balls (the gated wide ones included), Rigid 0 and 1, 30 / 60 / 144; row 64b asserts
--      no hovering near foot. (m79, built into row 64c) `liftOnBw` (the lift on the gated weight): the row requires it to
--      put a foot >= 0.05 up. (m80) footwork without the one-pair cap (k from the travel): row 46b (first fail "one pair"
--      at |d| 2.75 lead 0.6), hand-run 2026-12-07, reverted.
--   62 (A-228, OneStepClose 1 on the one-step balls, the built path = TiltSide 12 + lever 1): the low / waist balls
--      within their lean gap + 0.10 (right-waist: <= 0.80, A-228); the high balls never wider than OneStepClose 0's
--      built gap; 144 vs 60 and 30 vs 60 fps <= 0.10 on every ball (A-229: FrameCap as 720 deg/s; the high balls' 30 fps
--      was printed under Q-177). Row 62's "never widens the lean pipeline's gap" stays on OneStepClose 0's
--      plans (with 1 it would hold on the low / waist balls only, A-228).

local ArmReach = require("../src/shared/ArmReach")
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config") :: any
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local fs = require("@lune/fs")
local AnimCheckpoint = require("../src/shared/AnimCheckpoint")
local BallSim = require("../src/shared/BallSim")
local ReceiveContact = require("../src/shared/ReceiveContact")
local ReplayTrack = require("../src/shared/ReplayTrack")
local ReplayView = require("../src/shared/ReplayView")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

-- A-243 (5:55 PM Dec 7): Config's defaults are now the flipped side (Rigid 1, OneStepClose 1). This spec's shared P pins the
-- legacy side (Rigid 0, OneStepClose 0) so the rows written against it keep testing that code, which stays (FLIPPED, not
-- deleted); the Rigid rows clone it with Rigid / OneStepClose 1 (P1), which is today's live default (rows 46b and 53 check Config).
local P: ReceiveContact.Params = table.clone(Config.Anim.ReceiveContact)
P.Rigid = 0
P.OneStepClose = 0
local R = Config.Ball.Diameter / 2
local G = Config.Ball.Gravity
local FPS = { 30, 60, 144 }
local ROOT = CFrame.lookAt(Vector3.new(-20, 3, 0), Vector3.new(-10, 3, 0)) -- side A, facing the net (+X)
local T0 = 1000

local function flatDot(a: Vector3, b: Vector3): number
	local f = Vector3.new(b.X, 0, b.Z).Unit
	return a.X * f.X + a.Z * f.Z
end

local function angle(a: Vector3, b: Vector3): number
	return math.deg(math.acos(math.clamp(a.Unit:Dot(b.Unit), -1, 1)))
end

-- a path that passes through `at` at time T0 + 0.6 with velocity `v` there
local function pathThrough(at: Vector3, v: Vector3): Trajectory.Trajectory
	local dt = 0.6
	local v0 = v + Vector3.new(0, G * dt, 0)
	local p0 = at - v0 * dt + Vector3.new(0, 0.5 * G * dt * dt, 0)
	return Trajectory.new(p0, v0, T0, nil, G, 0)
end

local BALLS = {
	{ name = "straight", v = Vector3.new(-40, -2, 1) },
	{ name = "lob", v = Vector3.new(-15, -20, 3) },
	{ name = "spike", v = Vector3.new(-70, -35, -5) },
}

return function(test)
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"row 21: a box entry after a closest approach outside the box is the contact (R-207, 30 / 60 / 144)",
		"row 24: the body layer moves the platform out to the ball (realised reach on the box points)",
		"row 33 (T-202 item 7): the drawn ball's nudge around an armed receive, in the renderer's frame order",
		"row 55 (T-202 part 2d): arming at entry - 0.17 / - 0.28 keeps dw, dbw <= 1.5 x the unarmed step",
	})
	test("row 1: the sweet spot is RootOffset.Receive's point and turns with the root", function()
		local ro = Config.BallPhysicsEditor.RootOffset.Receive
		expect.equal(P.Forward, ro.Back, "Forward = RootOffset.Receive.Back")
		expect.equal(P.Up, ro.Down, "Up = RootOffset.Receive.Down")
		expect.vecNear(ReceiveContact.sweetSpot(ROOT, P), Vector3.new(-20 + 1.4, 3.2, 0), 1e-5, "facing +X")
		local turned = ROOT * CFrame.Angles(0, math.rad(90), 0)
		local s = ReceiveContact.sweetSpot(turned, P)
		expect.near((s - Vector3.new(-20, 3.2, 0)).Magnitude, 1.4, 1e-5, "1.4 ahead after a turn")
		expect.near(flatDot(s - turned.Position, turned.LookVector), 1.4, 1e-5, "along the new facing")
	end)

	test("row 2: predict finds the closest approach (30 / 60 / 144), a given entry wins (R-207)", function()
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		for _, ball in BALLS do
			local traj = pathThrough(sweet + Vector3.new(0, 0.6, 0.3), ball.v)
			-- brute force truth
			local bestT, best = T0, math.huge
			for i = 0, 120000 do
				local t = T0 + i * 1e-5
				local d = (Trajectory.positionAt(traj, t) - sweet).Magnitude
				if d < best then
					bestT, best = t, d
				end
			end
			for _, fps in FPS do
				local now = T0 + math.floor(0.25 * fps) / fps
				local c = ReceiveContact.predict(traj, now, sweet, P)
				expect.truthy(c ~= nil, `{ball.name} @ {fps}: a contact`)
				local cc = c :: ReceiveContact.Contact
				expect.near(cc.tc, bestT, 1e-3, `{ball.name} @ {fps}: tc`)
				expect.near(cc.miss, best, 1e-3, `{ball.name} @ {fps}: miss`)
				expect.vecNear(
					cc.pc,
					Trajectory.positionAt(traj, cc.tc),
					1e-4,
					`{ball.name} @ {fps}: pc on the path`
				)
				local early =
					ReceiveContact.predict(traj, now, sweet, P, bestT - 0.05) :: ReceiveContact.Contact
				expect.near(early.tc, bestT - 0.05, 1e-9, `{ball.name} @ {fps}: an earlier entry wins`)
				local late =
					ReceiveContact.predict(traj, now, sweet, P, bestT + 0.05) :: ReceiveContact.Contact
				expect.near(
					late.tc,
					bestT + 0.05,
					1e-9,
					`{ball.name} @ {fps}: a later entry wins too (R-207)`
				)
				local outside =
					ReceiveContact.predict(traj, now, sweet, P, now + P.Horizon + 0.1) :: ReceiveContact.Contact
				expect.near(
					outside.tc,
					bestT,
					1e-3,
					`{ball.name} @ {fps}: an entry past the horizon is ignored`
				)
				local before =
					ReceiveContact.predict(traj, now, sweet, P, now - 0.01) :: ReceiveContact.Contact
				expect.near(before.tc, bestT, 1e-3, `{ball.name} @ {fps}: an entry before now is ignored`)
			end
		end
		local far = pathThrough(sweet + Vector3.new(0, 0, 9), Vector3.new(-40, -2, 0))
		expect.equal(ReceiveContact.predict(far, T0, sweet, P), nil, "a ball 9 studs to the side: no contact")
	end)

	test("row 3: the pc spring closes without overshoot, under its speed cap; re-pick on a jump", function()
		local start = Vector3.new(0, 0, 0)
		local fresh = ReceiveContact.spring(nil, start, 1 / 60, P)
		expect.vecNear(fresh.pos, start, 0, "fresh at the goal")
		for _, fps in FPS do
			local dt = 1 / fps
			local s = fresh
			local goal = Vector3.new(0, 0, 5) -- far enough that the cap binds (the free spring peaks ~64 studs/s)
			local prevZ, closedAt = 0, nil :: number?
			for f = 1, fps do
				local before = s.pos
				s = ReceiveContact.spring(s, goal, dt, P)
				local moved = (s.pos - before).Magnitude
				expect.truthy(moved <= P.MaxSpeed * dt + 1e-6, `@{fps} frame {f}: moved {moved}`)
				expect.truthy(s.pos.Z <= 5 + 1e-6, `@{fps} frame {f}: no overshoot ({s.pos.Z})`)
				expect.truthy(s.pos.Z >= prevZ - 1e-9, `@{fps} frame {f}: monotone`)
				prevZ = s.pos.Z
				if not closedAt and (goal - s.pos).Magnitude < 0.02 then
					closedAt = f * dt
				end
			end
			expect.truthy(
				closedAt ~= nil and (closedAt :: number) <= 0.4,
				`@{fps}: closed by 0.4 s ({closedAt})`
			)
		end
		local s = ReceiveContact.spring(fresh, Vector3.new(0, 0, 1.4), 1 / 60, P)
		expect.equal(s.repicked, false, "a 1.4-stud goal move: no re-pick")
		s = ReceiveContact.spring(s, Vector3.new(0, 0, 1.4 + 1.6), 1 / 60, P)
		expect.equal(s.repicked, true, "a 1.6-stud goal jump: re-pick")
		local held = ReceiveContact.spring(s, Vector3.new(5, 5, 5), 0, P)
		expect.vecNear(held.pos, s.pos, 0, "dt 0 holds")
	end)

	test("row 4: the reach budget per axis over >= 405 points across the receive box (R-205)", function()
		local box, size = TouchMath.receiveBox(ROOT, 1)
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		local points: { { pt: Vector3, face: string } } = {}
		local h = size / 2 + Vector3.new(R, R, R)
		-- the skin (the ball's centre at the touch of a buffered press / bot): 6 faces x 9 x 9, named in the root's frame
		-- (box local X = sideways, Y = the slab's thickness (top / bottom), Z = the tilted length (front / back))
		local n = 9
		for i = 0, n - 1 do
			for j = 0, n - 1 do
				local a, c = -1 + 2 * i / (n - 1), -1 + 2 * j / (n - 1)
				for _, f in
					{
						{ "sides", Vector3.new(h.X, a * h.Y, c * h.Z) },
						{ "sides", Vector3.new(-h.X, a * h.Y, c * h.Z) },
						{ "top", Vector3.new(a * h.X, h.Y, c * h.Z) },
						{ "bottom", Vector3.new(a * h.X, -h.Y, c * h.Z) },
						{ "length+", Vector3.new(a * h.X, c * h.Y, h.Z) },
						{ "length-", Vector3.new(a * h.X, c * h.Y, -h.Z) },
					}
				do
					table.insert(points, { pt = box * (f[2] :: Vector3), face = f[1] :: string })
				end
			end
		end
		-- the interior (the ball's centre at a well-timed press)
		for i = 0, 8 do
			for j = 0, 2 do
				for k = 0, 8 do
					local l = Vector3.new(-1 + i / 4, -1 + j, -1 + k / 4) * (size / 2)
					table.insert(points, { pt = box * l, face = "interior" })
				end
			end
		end
		expect.truthy(#points >= 405, `{#points} points`)
		local caps = {
			X = { P.LungeReach, P.HipShift, ReceiveContact.leanReach(P), P.ArmSide, P.SlideMax, P.CheatMax },
			Z = { P.StepReach, P.ForeHips, P.ForeLean, P.ArmFore, 0, P.ForeCheat },
			Y = { P.VertReach, P.VertHips, P.VertLean, P.ArmVert, 0, P.VertCheat },
		}
		local totals = {}
		for axis, list in caps do
			local t = 0
			for _, c in list do
				t += c
			end
			totals[axis] = t
		end
		local perFace: { [string]: { number } } = {}
		local covered = 0
		for _, e in points do
			local pt = e.pt
			local d = ROOT:VectorToObjectSpace(pt - sweet)
			local b = ReceiveContact.budget(d, P)
			local layers = { b.lunge, b.hips, b.spine, b.arms, b.slide, b.cheat }
			for axis, list in caps do
				local want = math.abs((d :: any)[axis])
				local sum = 0
				for i, layer in layers do
					local s = math.abs((layer :: any)[axis])
					if i < 6 then -- the cheat is capped as a vector below
						expect.truthy(s <= list[i] + 1e-6, `{axis} share {i} within its cap at {pt}`)
						if i > 1 and s > 1e-9 then
							expect.near(
								math.abs((layers[i - 1] :: any)[axis]),
								list[i - 1],
								1e-6,
								`{axis}: layer {i} only after layer {i - 1} is full at {pt}`
							)
						end
						if s > 1e-9 then
							expect.truthy(
								math.sign((layer :: any)[axis]) == math.sign((d :: any)[axis]),
								`{axis} share {i} points toward the ball`
							)
						end
					end
					sum += s
				end
				expect.truthy(sum <= want + 1e-5, `{axis}: shares never exceed the reach at {pt}`)
			end
			expect.truthy(b.cheat.Magnitude <= P.CheatMax + 1e-9, "cheat <= CheatMax")
			local layered = b.lunge + b.hips + b.spine + b.arms + b.slide + b.cheat
			expect.near(b.miss, (d - layered).Magnitude, 1e-5, `shares + miss = reach at {pt}`)
			local inside = math.abs(d.X) <= totals.X - P.CheatMax
				and math.abs(d.Z) <= totals.Z - P.ForeCheat
				and math.abs(d.Y) <= totals.Y - P.VertCheat
			if inside then
				expect.near(b.miss, 0, 1e-6, `covered before the cheat: no miss at {pt}`)
			end
			local f = perFace[e.face] or { 0, 0 }
			perFace[e.face] = f
			f[2] += 1
			if b.miss <= 1e-6 then
				covered += 1
				f[1] += 1
			end
		end
		local parts = {}
		for _, face in { "sides", "top", "bottom", "length+", "length-", "interior" } do
			local f = perFace[face]
			table.insert(parts, string.format("%s %d/%d (%.0f %%)", face, f[1], f[2], 100 * f[1] / f[2]))
		end
		print(
			string.format(
				"[ReceiveContact] R-205 budget per axis: side %.2f, fore/aft %.2f, up/down %.2f studs: %d of %d box points covered (%.0f %%); %s",
				totals.X,
				totals.Z,
				totals.Y,
				covered,
				#points,
				100 * covered / #points,
				table.concat(parts, ", ")
			)
		)
	end)

	test("row 5: zone weights partition 1, the right corners at the extremes", function()
		for s = -1.2, 1.2, 0.1 do
			for y = -2.5, 3, 0.25 do
				local w = ReceiveContact.zoneWeights(s, y, P)
				local sum, count = 0, 0
				for _, v in w do
					expect.truthy(v >= -1e-12 and v <= 1 + 1e-12, "weight in [0, 1]")
					sum += v
					count += 1
				end
				expect.equal(count, 9, "nine zones")
				expect.near(sum, 1, 1e-9, `sum at side {s} height {y}`)
			end
		end
		expect.near(
			ReceiveContact.zoneWeights(0, P.WaistY, P).WaistCentre,
			1,
			1e-12,
			"the sweet spot: WaistCentre"
		)
		expect.near(ReceiveContact.zoneWeights(-1, P.LowY, P).LowLeft, 1, 1e-12, "LowLeft")
		expect.near(ReceiveContact.zoneWeights(1, P.LowY - 3, P).LowRight, 1, 1e-12, "LowRight (clamped)")
		expect.near(ReceiveContact.zoneWeights(-2, P.HighY, P).HighLeft, 1, 1e-12, "HighLeft (clamped)")
		expect.near(ReceiveContact.zoneWeights(1, P.HighY + 1, P).HighRight, 1, 1e-12, "HighRight")
		expect.near(ReceiveContact.zoneWeights(0 / 0, 0 / 0, P).WaistCentre, 1, 1e-12, "NaN -> WaistCentre")
		local prev = -1
		for s = -1, 1, 0.05 do
			local w = ReceiveContact.zoneWeights(s, P.WaistY, P)
			expect.truthy(w.WaistRight >= prev - 1e-12, "WaistRight never falls as the side grows")
			prev = w.WaistRight
		end
	end)

	test("row 6: a zone re-pick blends from -> to over Inertia", function()
		local from = ReceiveContact.zoneWeights(-1, P.WaistY, P)
		local to = ReceiveContact.zoneWeights(1, P.HighY, P)
		local a = ReceiveContact.zoneBlend(from, to, 0, P)
		local b = ReceiveContact.zoneBlend(from, to, P.Inertia, P)
		for k, v in from do
			expect.near(a[k], v, 1e-12, `{k} at 0`)
		end
		for k, v in to do
			expect.near(b[k], v, 1e-12, `{k} at Inertia`)
		end
		local mid = ReceiveContact.zoneBlend(from, to, P.Inertia / 2, P)
		local sum = 0
		for _, v in mid do
			sum += v
		end
		expect.near(sum, 1, 1e-9, "sum midway")
		expect.near(mid.WaistLeft, 0.5, 1e-9, "half way at Inertia / 2 (smoothstep)")
	end)

	test("row 7: the hip shift moves at most HipSpeed x dt a frame", function()
		for _, fps in FPS do
			local dt = 1 / fps
			local pos, goal = Vector3.zero, Vector3.new(1, 0, 0)
			for _ = 1, fps do
				local nxt = ReceiveContact.rateLimit(pos, goal, P.HipSpeed, dt)
				expect.truthy((nxt - pos).Magnitude <= P.HipSpeed * dt + 1e-6, `@{fps}`)
				pos = nxt
			end
			expect.vecNear(pos, goal, 1e-6, `@{fps}: lands on the goal`)
		end
	end)

	test("row 8: the platform IK weight: lead, full, held one frame past tc, released", function()
		local tc = T0 + 1
		for _, fps in FPS do
			local frame = 1 / fps
			expect.equal(ReceiveContact.ikWeight(tc - P.IkLead, tc, frame, P), 0, `@{fps}: 0 at tc - IkLead`)
			expect.equal(ReceiveContact.ikWeight(tc - P.IkLead - 0.1, tc, frame, P), 0, `@{fps}: 0 before`)
			expect.near(
				ReceiveContact.ikWeight(tc - P.IkFull, tc, frame, P),
				1,
				1e-9,
				`@{fps}: full at tc - IkFull`
			)
			expect.near(ReceiveContact.ikWeight(tc, tc, frame, P), 1, 1e-9, `@{fps}: full at tc`)
			expect.near(
				ReceiveContact.ikWeight(tc + frame, tc, frame, P),
				1,
				1e-9,
				`@{fps}: full on the frame after`
			)
			expect.truthy(
				ReceiveContact.ikWeight(tc + frame + 0.5 * P.IkRelease, tc, frame, P) < 1,
				`@{fps}: letting go`
			)
			expect.near(
				ReceiveContact.ikWeight(tc + frame + P.IkRelease, tc, frame, P),
				0,
				1e-9,
				`@{fps}: out`
			)
			local prev, peaked = 0, false
			for i = 0, 100 do
				local t = tc - 0.4 + i * 0.008
				local w = ReceiveContact.ikWeight(t, tc, frame, P)
				if w < prev - 1e-12 then
					peaked = true
					expect.truthy(t > tc + frame, `@{fps}: only falls after tc + frame ({t - tc})`)
				elseif peaked then
					expect.truthy(w <= prev + 1e-12, `@{fps}: never rises again`)
				end
				prev = w
			end
		end
	end)

	test("row 9: the spine lean", function()
		local tc = T0 + 1
		local lr = ReceiveContact.leanReach(P)
		expect.near(lr, P.SpineHeight * math.sin(math.rad(P.MaxLean)), 1e-12, "lean reach")
		expect.equal(ReceiveContact.leanDeg(tc - P.LeanLead - 0.01, tc, lr, P), 0, "0 before the lead")
		expect.near(ReceiveContact.leanDeg(tc, tc, lr, P), P.MaxLean, 1e-9, "full share -> MaxLean")
		expect.near(ReceiveContact.leanDeg(tc, tc, lr / 2, P), P.MaxLean / 2, 1e-9, "half share -> half")
		expect.near(ReceiveContact.leanDeg(tc, tc, 9, P), P.MaxLean, 1e-9, "capped")
		expect.equal(ReceiveContact.leanDeg(tc, tc, 0, P), 0, "no share, no lean")
	end)

	test("row 10: the per-frame step limit", function()
		local tc = T0 + 1
		for _, fps in FPS do
			local dt = 1 / fps
			for _, t in { tc - 0.5, tc - 0.05, tc } do
				-- A-229: FrameCap is a rate (12 a 60-fps frame = 720 deg/s): <= 720 x dt at every fps
				expect.truthy(
					ReceiveContact.stepLimit(dt, t, tc, P) <= 720 * dt + 1e-9,
					`@{fps}: <= 720 deg/s`
				)
			end
			expect.near(ReceiveContact.frameBar(dt, P), 720 * dt, 1e-9, `frameBar @{fps}`)
		end
		expect.near(ReceiveContact.stepLimit(1 / 60, tc - 0.3, tc, P), 6, 1e-9, "6 a 60-fps frame")
		expect.near(ReceiveContact.stepLimit(1 / 60, tc - 0.05, tc, P), 12, 1e-9, "12 in the last 0.1 s")
		-- A-229: 24 at 30 fps in the last 0.1 s (was 12: FrameCap a drawn frame = 360 deg/s there), 5 at 144
		expect.near(
			ReceiveContact.stepLimit(1 / 30, tc - 0.05, tc, P),
			24,
			1e-9,
			"24 a 30-fps frame in the last 0.1 s"
		)
		expect.near(
			ReceiveContact.stepLimit(1 / 144, tc - 0.05, tc, P),
			5,
			1e-9,
			"5 a 144-fps frame in the last 0.1 s"
		)
		-- a LastRate over 720 is held to the rate; the old per-frame cap (the mutant) gives 12 at 30 fps
		local fast = table.clone(P) :: any
		fast.LastRate = 1440
		expect.near(
			ReceiveContact.stepLimit(1 / 30, tc - 0.05, tc, fast),
			24,
			1e-9,
			"FrameCap x 60 x dt holds a faster LastRate"
		)
		ReceiveContact._mutateForTests("frameCapPerFrame", true)
		local old = ReceiveContact.stepLimit(1 / 30, tc - 0.05, tc, P)
		ReceiveContact._mutateForTests("frameCapPerFrame", false)
		expect.near(old, 12, 1e-9, "the mutant: 12 a 30-fps frame")
		expect.equal(P.FrameCap, 12, "the row's 12 deg a 60-fps frame")
	end)

	test("row 11: the platform normal and target", function()
		local ball = Vector3.new(-18, 3.5, 0)
		local toBall = Vector3.new(1, 0, 0)
		-- receives: the outgoing path to the setter (up and forward), incoming from the other half
		local count = 0
		for _, vin in
			{
				Vector3.new(-40, -10, 2),
				Vector3.new(-30, -25, 0),
				Vector3.new(-60, -40, 5),
				Vector3.new(-12, -30, 4),
			}
		do
			for _, vout in { Vector3.new(8, 35, 4), Vector3.new(14, 30, -6), Vector3.new(3, 40, 0) } do
				local target, n = ReceiveContact.platform(ball, vin, vout, R, toBall, false, P)
				expect.near(angle(n, vout), angle(n, -vin), 1e-3, "n bisects -vIn and vOut")
				expect.near((target - ball).Magnitude, R, 1e-5, "on the ball's surface")
				expect.vecNear(target, ball - n * R, 1e-5, "below the ball along -n")
				if angle(-vin, vout) <= 40 then
					count += 1
					expect.truthy(
						angle(n, vout) <= 20 + 1e-6,
						`within 20 deg of the outgoing path ({angle(n, vout)})`
					)
				end
				local _, nd = ReceiveContact.platform(ball, vin, vout, R, toBall, true, P)
				expect.near(
					math.deg(math.asin(nd.Y)) - math.deg(math.asin(n.Y)),
					P.DigBias,
					1e-3,
					"a dig tips it up"
				)
			end
		end
		expect.truthy(count >= 3, `{count} receives with a turn <= 40 deg`)
		-- a ball already past the body (coming from behind, out the front): the platform stays on the body's side
		local _, nb = ReceiveContact.platform(
			ball,
			Vector3.new(30, -10, 0),
			Vector3.new(-30, 20, 0),
			R,
			toBall,
			false,
			P
		)
		expect.truthy(nb:Dot(toBall) >= -1e-9, `the normal never points back at the body ({nb})`)
	end)

	test("row 12: the forearm point, not the hands", function()
		local lw, rw = Vector3.new(-0.5, 2, -2), Vector3.new(0.5, 2, -2)
		local le, re = Vector3.new(-0.6, 2.5, -1), Vector3.new(0.6, 2.5, -1)
		local f = ReceiveContact.forearmPoint(lw, rw, le, re, P.Proximal)
		local l = lw + (le - lw).Unit * P.Proximal
		local r = rw + (re - rw).Unit * P.Proximal
		expect.vecNear(f, (l + r) / 2, 1e-6, "midway between the two forearm points")
		expect.truthy((f - (lw + rw) / 2).Magnitude > 0.2, "not on the wrists")
		expect.near(P.Proximal, 0.25, 1e-12, "0.25 stud (7 cm) up the forearm")
	end)

	test(
		"row 13: the ball cheat eases in over CheatLead s, closes a small gap at tc, caps vertical-first (R-206)",
		function()
			local tc = T0 + 0.6
			local small = Vector3.new(0.1, 0.2, -0.2) -- 0.3 studs
			expect.near(P.CheatLead, 0.05, 1e-12, "CheatLead 0.05 s (3 frames at 60)")
			for _, fps in FPS do
				local dt = 1 / fps
				-- frame starts on the fps grid from T0 (as row 2), tc between two of them
				local f0 = math.floor((tc - 0.2 - T0) * fps)
				local first: number? = nil
				for f = f0, f0 + math.ceil(0.4 * fps) do
					local t = T0 + f * dt
					local c = ReceiveContact.cheat(small, t, tc, P)
					if t < tc - P.CheatLead then
						expect.vecNear(c, Vector3.zero, 1e-12, `@{fps}: nothing before tc - CheatLead`)
					end
					if t >= tc and not first then
						first = t
						expect.truthy(
							(small - c).Magnitude <= 0.1,
							`@{fps}: the first frame at / after tc: <= 0.1 left`
						)
					end
				end
				expect.truthy(first ~= nil, `@{fps}: a frame reached tc`)
				-- the ease at tc - CheatLead / 2 is 0.5, within one frame's share on this frame grid
				local mid = tc - P.CheatLead / 2
				local fm = T0 + math.floor((mid - T0) * fps + 0.5) * dt
				local e = ReceiveContact.cheat(small, fm, tc, P).Magnitude / small.Magnitude
				expect.truthy(
					math.abs(e - 0.5) <= dt / P.CheatLead + 1e-9,
					`@{fps}: ease {e} at tc - CheatLead / 2`
				)
			end
			expect.vecNear(
				ReceiveContact.cheat(small, tc - P.CheatLead / 2, tc, P),
				small / 2,
				1e-6,
				"exactly 0.5 midway"
			)
			local tall = ReceiveContact.cheat(Vector3.new(0, 1, 0), tc, tc, P)
			expect.vecNear(tall, Vector3.new(0, P.CheatMax, 0), 1e-6, "a 1-stud vertical gap: 0.5 up")
			local mixed = ReceiveContact.cheat(Vector3.new(0.6, 0.4, 0), tc + 0.01, tc, P)
			expect.near(mixed.Magnitude, P.CheatMax, 1e-6, "capped at CheatMax")
			expect.near(mixed.Y, 0.4, 1e-6, "the vertical part first, whole")
			expect.near(mixed.X, math.sqrt(P.CheatMax ^ 2 - 0.16), 1e-6, "the rest sideways")
			for _, g in { Vector3.new(3, 0, 0), Vector3.new(-2, -2, 1), Vector3.new(0, -7, 0) } do
				for k = -6, 6 do
					expect.truthy(
						ReceiveContact.cheat(g, tc + k * 0.01, tc, P).Magnitude <= P.CheatMax + 1e-6,
						"never past CheatMax"
					)
				end
			end
		end
	)

	test("row 14: the cheat after the touch, in seconds (R-206: the same at 30 / 60 / 144)", function()
		local along = Vector3.new(0, 1, 0)
		local off = Vector3.new(0.3, 0.4, 0)
		expect.vecNear(ReceiveContact.decay(off, along, 0, P), off, 1e-6, "since 0: unchanged")
		expect.near(P.SideTime, 0.05, 1e-12, "SideTime 0.05 s (3 frames at 60)")
		for _, fps in FPS do
			local dt = 1 / fps
			-- frame by frame after the touch, as the wiring will count it
			local reached = false
			for f = 0, math.ceil(0.2 * fps) do
				local since = f * dt
				local d = ReceiveContact.decay(off, along, since, P)
				if since >= P.SideTime - 1e-9 then
					expect.near(d.X, 0, 1e-9, `@{fps}: the sideways part gone by SideTime ({since})`)
					reached = true
				end
			end
			expect.truthy(reached, `@{fps}: frames past SideTime`)
			-- 0.1 s after the touch on this frame grid (an exact frame at 30 / 60; at 144 the nearest is evaluated at 0.1)
			local d = ReceiveContact.decay(off, along, 0.1, P)
			expect.near(d.Y, 0.4 * 0.85 ^ 6, 1e-6, `@{fps}: the along part at 0.1 s = 0.85 ^ 6`)
			local fr = math.floor(0.1 * fps + 0.5)
			local dn = ReceiveContact.decay(off, along, fr * dt, P)
			expect.near(
				dn.Y,
				0.4 * P.AlongDecay ^ (fr * dt * 60),
				1e-6,
				`@{fps}: frame {fr}: along x AlongDecay ^ (s x 60)`
			)
			expect.truthy(
				math.abs(dn.Y - 0.4 * 0.85 ^ 6) <= 0.4 * (1 - 0.85 ^ (60 * dt / 2)) + 1e-6,
				`@{fps}: frame {fr} within half a frame of the 0.1 s value`
			)
		end
		local d1 = ReceiveContact.decay(off, along, 1 / 60, P)
		expect.near(d1.Y, 0.4 * 0.85, 1e-6, "0.85 after one 60-fps frame")
	end)
	test("row 15: the nominal pass and the reach gate", function()
		local d = ReceiveContact.passDir(ROOT, P)
		expect.near(d.Magnitude, 1, 1e-6, "unit")
		expect.near(
			math.deg(math.atan2(d.Y, Vector3.new(d.X, 0, d.Z).Magnitude)),
			math.deg(math.atan(P.PassRise)),
			1e-4,
			"rise"
		)
		expect.truthy(flatDot(d, ROOT.LookVector) > 0, "along the facing")
		local full = ReceiveContact.reachTotal(P)
		expect.near(
			full,
			2.5 + 1.0 + 1.6 * math.sin(math.rad(15)) + 0.3 + 0.4 + 0.5,
			1e-6,
			"the whole budget (sideways, R-205)"
		)
		expect.equal(ReceiveContact.gate(0, P), 1, "0 miss")
		expect.equal(ReceiveContact.gate(full, P), 1, "at the budget")
		expect.equal(ReceiveContact.gate(P.PredictRadius, P), 0, "at PredictRadius")
		expect.equal(ReceiveContact.gate(P.PredictRadius + 3, P), 0, "past it")
		expect.equal(ReceiveContact.gate(0 / 0, P), 0, "NaN")
		expect.equal(ReceiveContact.gate(math.huge, P), 0, "inf")
		local last = 1
		for i = 0, 100 do
			local g = ReceiveContact.gate(full + (P.PredictRadius - full) * i / 100, P)
			expect.truthy(g <= last + 1e-12 and g >= 0, "never rising with the miss")
			last = g
		end
	end)

	test("row 16: limitAngles", function()
		local prev = { 10, -20, 5, 30 }
		local want = { 40, -60, 5.5, 0 }
		local out = ReceiveContact.limitAngles(prev, want, 6)
		for i = 1, 4 do
			expect.truthy(math.abs(out[i] - prev[i]) <= 6 + 1e-9, `angle {i} within the cap`)
		end
		expect.near(out[3], 5.5, 1e-9, "a small step taken whole")
		local free = ReceiveContact.limitAngles(nil, want, 6)
		expect.truthy(free ~= want and free[1] == 40 and free[2] == -60, "no last frame: the solve as is")
		local cur = prev
		for _ = 1, 10 do
			cur = ReceiveContact.limitAngles(cur, want, 6)
		end
		for i = 1, 4 do
			expect.near(cur[i], want[i], 1e-9, `angle {i}: a held target is reached`)
		end
	end)

	test("row 17: frame on a drawn path at 30 / 60 / 144", function()
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		for _, ball in BALLS do
			local at = sweet + Vector3.new(0, 0.6, 0.5)
			local traj = pathThrough(at, ball.v)
			local truth = ReceiveContact.predict(traj, T0, sweet, P) :: ReceiveContact.Contact
			local tc = truth.tc
			for _, fps in FPS do
				local dt = 1 / fps
				local st: ReceiveContact.FrameState = {}
				local seen = false
				local tcSeen: number? = nil
				for i = 0, math.ceil((0.6 + 0.6) * fps) do
					local t = T0 + i * dt
					local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, P)
					local w = if f then f.w else 0
					if t < tc - P.IkLead - 1e-9 then
						expect.truthy(w <= 1e-9, `{ball.name} @ {fps}: 0 before tc - IkLead ({t - tc})`)
					elseif t >= tc - P.IkFull + 1e-9 and t <= tc + dt then
						expect.near(
							w,
							1,
							1e-6,
							`{ball.name} @ {fps}: full from tc - IkFull to tc + frame ({t - tc})`
						)
					elseif t >= tc + dt + P.IkRelease - 1e-9 then
						expect.truthy(w <= 1e-6, `{ball.name} @ {fps}: let go after the release ({t - tc})`)
					end
					if f then
						seen = true
						tcSeen = f.tc
						expect.near(
							(f.pc - f.target).Magnitude,
							R,
							1e-6,
							`{ball.name} @ {fps}: on the surface`
						)
						expect.vecNear(f.target, f.pc - f.n * R, 1e-6, `{ball.name} @ {fps}: along -n`)
					end
				end
				expect.truthy(seen, `{ball.name} @ {fps}: a contact`)
				expect.near(tcSeen :: number, tc, 1e-3, `{ball.name} @ {fps}: the kept tc`)
			end
			-- first seen already leaving
			local late: ReceiveContact.FrameState = {}
			expect.equal(
				ReceiveContact.frame(late, traj, tc + 0.05, 1 / 60, ROOT, R, P),
				nil,
				`{ball.name}: leaving`
			)
		end
		-- a ball past the whole budget but inside PredictRadius: gated down; past PredictRadius: nil
		local mid = pathThrough(sweet + Vector3.new(0, 0, 6.2), Vector3.new(-40, -2, 0))
		local st: ReceiveContact.FrameState = {}
		local peak = 0
		for i = 0, 72 do
			local f = ReceiveContact.frame(st, mid, T0 + i / 60, 1 / 60, ROOT, R, P)
			peak = math.max(peak, if f then f.w else 0)
		end
		expect.truthy(peak < 0.5, `6.2 studs to the side: gated (peak {peak})`)
		local far = pathThrough(sweet + Vector3.new(0, 0, 9), Vector3.new(-40, -2, 0))
		expect.equal(ReceiveContact.frame({}, far, T0, 1 / 60, ROOT, R, P), nil, "9 studs: nil")
	end)

	local STANCE = PoseMath.expand(Config.Anim.Poses.Stance)
	local RIG = ArmReach.T062
	local SOFT = Config.Anim.Reach.Soft
	local function grid(): { Vector3 }
		local out = {}
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		for i = 0, 12 do
			for j = 0, 8 do
				for k = 0, 4 do
					local side = -1.5 + i * 0.25
					local up = -1 + j * 0.25
					local fwd = -0.6 + k * 0.35
					out[#out + 1] = sweet + Vector3.new(fwd, up, side)
				end
			end
		end
		return out
	end
	local TORSO = ArmReach.torsoFrame(ROOT, STANCE, RIG)
	local function posed(solved: { [string]: { number } }, w: number): PoseMath.Pose
		local pose = STANCE
		for _, side in ArmReach.Arms.Receive do
			local a = solved[side]
			pose = ArmReach.apply(pose, side, a[1], a[2], a[3], a[4], w)
		end
		return pose
	end

	test("row 18: the forearm platform lands on >= 405 contact points wherever the arms reach", function()
		local pts = grid()
		expect.truthy(#pts >= 405, `{#pts} points`)
		local covered, landed, handGap = 0, 0, 0
		local reachable: { Vector3 } = {}
		for _, target in pts do
			local _, best = ArmReach.solvePlatform(TORSO, STANCE, target, RIG, SOFT, P.Proximal, 6)
			if best <= 0.05 then
				covered += 1
				table.insert(reachable, target)
				local solved = ArmReach.solvePlatform(TORSO, STANCE, target, RIG, SOFT, P.Proximal, P.Passes)
				local pose = posed(solved, 1)
				local fp = ArmReach.platformPoint(TORSO, pose, RIG, P.Proximal)
				local gap = (fp - target).Magnitude
				expect.truthy(gap <= 0.15, `platform point {gap} from {target}`)
				if gap <= 0.15 then
					landed += 1
				end
				local hands = (
					ArmReach.handPos("Left", TORSO, pose, RIG) + ArmReach.handPos("Right", TORSO, pose, RIG)
				) / 2
				handGap += (hands - target).Magnitude
			end
		end
		print(
			`[ReceiveContact] row 18: the arms put the platform on {covered} of {#pts} grid points; {landed} within 0.15 with {P.Passes} passes`
		)
		expect.truthy(covered >= 40, `the arms alone cover a real patch ({covered})`)
		expect.truthy(
			handGap / covered >= 0.3,
			`the hands sit off the target (mean {handGap / covered}): the forearms land`
		)
	end)

	test("row 19: on the contact frame at 30 / 60 / 144 (frame-driven, step-limited)", function()
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		local picks: { Vector3 } = {}
		for _, side in { -0.5, 0, 0.5 } do
			for _, up in { -0.5, -0.25, 0 } do
				for _, fwd in { -0.25, 0.1, 0.45 } do
					picks[#picks + 1] = sweet + Vector3.new(fwd, up, side)
				end
			end
		end
		local checked = 0
		for _, fps in FPS do
			local dt = 1 / fps
			for _, aim in picks do
				local _, best = ArmReach.solvePlatform(
					TORSO,
					STANCE,
					aim - Vector3.new(0, R, 0),
					RIG,
					SOFT,
					P.Proximal,
					6
				)
				if best <= 0.05 then
					local traj = pathThrough(aim, Vector3.new(-30, -12, 0))
					local st: ReceiveContact.FrameState = {}
					local prev: { [string]: { number } } = {}
					local tc = (ReceiveContact.predict(traj, T0, sweet, P) :: ReceiveContact.Contact).tc
					local n = math.floor((tc - T0) * fps + 1e-9)
					for i = 0, n do
						local t = T0 + i * dt
						local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, P)
						if f and f.w > 1e-3 then
							local solved = ArmReach.solvePlatform(
								TORSO,
								STANCE,
								f.target,
								RIG,
								SOFT,
								P.Proximal,
								P.Passes,
								prev
							)
							local cap = ReceiveContact.stepLimit(dt, t, f.tc, P)
							for _, side in ArmReach.Arms.Receive do
								local lim = ReceiveContact.limitAngles(prev[side], solved[side], cap)
								if prev[side] then
									for j = 1, 4 do
										expect.truthy(
											math.abs(lim[j] - prev[side][j])
												<= ReceiveContact.frameBar(dt, P) + 1e-9,
											"<= FrameCap x 60 x dt (A-229: 720 deg/s)"
										)
									end
								end
								prev[side] = lim
							end
							if i == n then
								expect.near(f.w, 1, 1e-6, `@ {fps}: full weight on the contact frame`)
								local fp = ArmReach.platformPoint(TORSO, posed(prev, f.w), RIG, P.Proximal)
								local gap = (fp - f.target).Magnitude
								expect.truthy(gap <= 0.15, `@ {fps} {aim - sweet}: contact-frame gap {gap}`)
								checked += 1
							end
						end
					end
				end
			end
		end
		expect.truthy(checked >= 30, `{checked} contact frames checked`)
	end)

	test("row 20: the wiring", function()
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local function has(needle: string, why: string)
			expect.truthy(string.find(src, needle, 1, true) ~= nil, why)
		end
		has("BallRenderer:GetBallTimes()", "the drawn ball's server time")
		has("{ traj = lastTraj, t = drawT }", "the drawn path")
		has("a.EvaluationThrottled", "the throttle skip")
		has("local f = ReceiveContact.frame(", "frame on the drawn path")
		has("path.traj,", "... on the drawn path")
		has("path.t,", "... at the drawn ball's time")
		has("ArmReach.solvePlatform(t, pose, rcTarget", "the platform solve")
		has("ReceiveContact.limitAngles(prev[side], solved[side], cap)", "the step limit")
		has("hit.w0 * ReceiveContact.ikWeight(now, hit.at, dt, rcP)", "held through the touch + one frame")
		has(
			"stepCharacter(rig.st, false, f.gameT, dt, ball, ballVel, path)",
			"the replay passes its recorded path"
		)
		local s1 = string.find(src, "ArmReach.solvePlatform(t, pose, rcTarget", 1, true) :: number
		local s2 =
			string.find(src, "pose = ArmReach.apply(pose, side, a[1], a[2], a[3], a[4], w)", 1, true) :: number
		expect.truthy(s1 < s2, "solve, then apply")
		local list = fs.readFile("src/shared/TuneList.luau")
		expect.truthy(string.find(list, '"Anim.ReceiveContact.On"', 1, true) ~= nil, "On listed")
		expect.equal(P.On, 1, "on by default (the human's ask)")
	end)

	-- `dyShift`: added to the search's heights over the sweet spot (the pinned row: 0, the band just over the thin slab's
	-- top face).
	local function row21(dyShift: number)
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		local function inBox(pos: Vector3): boolean
			return TouchMath.receiveSweepFraction(pos, pos, ROOT, 1, 0) ~= nil
		end
		-- the server's sweep: the first instant the ball (radius included) touches the receive box, 0.1 ms steps
		local function entry(traj: Trajectory.Trajectory): number?
			local step = 1e-4
			local prev = Trajectory.positionAt(traj, T0)
			for i = 1, 12000 do
				local t = T0 + i * step
				local pos = Trajectory.positionAt(traj, t)
				local fr = TouchMath.receiveSweepFraction(prev, pos, ROOT, 1, 0)
				if fr then
					return t - step + fr * step
				end
				prev = pos
			end
			return nil
		end
		-- a deterministic search over near-flat balls (35-70 studs/s, -13..20 deg off the facing, 1.2-2.4 studs over the
		-- sweet spot: the box's top face drops toward the front, R-207) for the one whose closest approach is outside the
		-- box and whose entry comes the most after it (>= 0.02 s)
		local found: { traj: Trajectory.Trajectory, entryT: number, closeT: number, what: string }? = nil
		for _, speed in { 35, 45, 57, 70 } do
			for _, yaw in { 5, 13, 20, -13 } do
				for _, dy0 in { 1.2, 1.6, 2.0, 2.4 } do
					local dy = dy0 + dyShift
					for _, dz in { -0.6, 0, 0.6 } do
						local dir = Vector3.new(-math.cos(math.rad(yaw)), -0.05, math.sin(math.rad(yaw)))
						local traj = pathThrough(sweet + Vector3.new(0, dy, dz), dir.Unit * speed)
						local c = ReceiveContact.predict(traj, T0 + 0.3, sweet, P)
						local e = entry(traj)
						if
							c
							and e
							and e > T0 + 0.3
							and e >= c.tc + 0.02
							and not inBox(Trajectory.positionAt(traj, c.tc))
							and (not found or e - c.tc > found.entryT - found.closeT)
						then
							found = {
								traj = traj,
								entryT = e,
								closeT = c.tc,
								what = `{speed} studs/s, {yaw} deg, {dy} up, {dz} side, closest {string.format(
									"%.2f",
									c.miss
								)}`,
							}
						end
					end
				end
			end
		end
		expect.truthy(found ~= nil, "a flat ball whose closest approach is outside the box, entering later")
		local f = found :: { traj: Trajectory.Trajectory, entryT: number, closeT: number, what: string }
		print(
			`[ReceiveContact row 21] {f.what}: the closest approach comes {string.format(
				"%.3f",
				f.entryT - f.closeT
			)} s before the box entry`
		)
		for _, fps in FPS do
			local now = T0 + math.floor(0.3 * fps) / fps
			local plain = ReceiveContact.predict(f.traj, now, sweet, P) :: ReceiveContact.Contact
			expect.truthy(
				plain.tc < f.entryT - 0.015,
				`@{fps}: without the entry, tc is the earlier closest approach`
			)
			local c = ReceiveContact.predict(f.traj, now, sweet, P, f.entryT)
			expect.truthy(c ~= nil, `@{fps}: a contact`)
			local cc = c :: ReceiveContact.Contact
			expect.near(cc.tc, f.entryT, 1e-9, `@{fps}: tc = the box entry`)
			expect.vecNear(cc.pc, Trajectory.positionAt(f.traj, f.entryT), 1e-6, `@{fps}: pc at the entry`)
		end
	end
	test(
		"row 21: a box entry after a closest approach outside the box is the contact (R-207, 30 / 60 / 144)",
		function()
			row21(0)
		end
	)
	-- T-244 batch report, the live twin. The search's balls pass 1.2-2.4 over the sweet spot: just over the thin slab's top
	-- face there. Today's box top over the sweet spot is higher (centre 0.95 up, 3.9 thick), so all of them are inside it
	-- at their closest approach and none is found. The twin moves the band up by the change of the box top over the
	-- sweet spot (the inflated box's highest point on the vertical through it, bisected, live vs the thin slab).
	-- Mutant (by hand, Dec 8): dyShift 0 on the live box finds no ball.
	local function boxTopOverSweet(): number
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		local lo, hi = sweet.Y, sweet.Y + 20
		local function inside(y: number): boolean
			local q = Vector3.new(sweet.X, y, sweet.Z)
			return TouchMath.receiveSweepFraction(q, q, ROOT, 1, 0) ~= nil
		end
		assert(inside(lo), "the sweet spot is in the box")
		for _ = 1, 60 do
			local mid = (lo + hi) / 2
			if inside(mid) then
				lo = mid
			else
				hi = mid
			end
		end
		return lo
	end
	test(
		"row 21: a box entry after a closest approach outside the box is the contact (R-207, 30 / 60 / 144) (live ball)",
		function()
			local live = boxTopOverSweet()
			local slab = Tune.withOverrides(
				{ ["Receive.BoxForward"] = 0, ["Receive.BoxUp"] = 0, ["Receive.BoxSize.Thickness"] = 1.6 },
				boxTopOverSweet
			)
			print(`[ReceiveContact row 21 live] the box top over the sweet spot: {live} (thin slab {slab})`)
			expect.truthy(live - slab > 0.5, "today's top is higher")
			row21(live - slab)
		end
	)

	-- T-202 part 2b: the body layer (ReceiveContact.body)
	local LEGS = { hipHalfWidth = 0.5, thigh = 0.863, shin = 0.9725, reach = Config.Anim.FootPin.Reach }
	local function bodyFor(
		d: Vector3,
		w: number
	): (PoseMath.Pose, ReceiveContact.BodyInfo?, ReceiveContact.Budget)
		local b = ReceiveContact.budget(d, P)
		local out, info = ReceiveContact.body(STANCE, b, ReceiveContact.zonesFor(b, d, P), w, LEGS, nil, P)
		return out, info, b
	end
	local function shoulders(pose: PoseMath.Pose): (Vector3, Vector3)
		local t = ArmReach.torsoFrame(CFrame.new(), pose, RIG)
		return ArmReach.shoulderPos("Left", t, RIG), ArmReach.shoulderPos("Right", t, RIG)
	end

	test("row 22: the body layer: off at w 0, the hips' speed cap, Right zones mirror Left", function()
		local b = ReceiveContact.budget(Vector3.new(3, 0, 0), P)
		local z = ReceiveContact.zonesFor(b, Vector3.new(3, 0, 0), P)
		local out = ReceiveContact.body(STANCE, b, z, 0, LEGS, nil, P)
		expect.equal(out, STANCE, "w 0: the pose itself")
		-- the hips' speed cap: a full lunge asked for on a frame after a still body moves the hips <= HipSpeed x dt
		local full = ReceiveContact.budget(Vector3.new(4.5, 0, 0), P)
		local zf = ReceiveContact.zonesFor(full, Vector3.new(4.5, 0, 0), P)
		local _, still = ReceiveContact.body(STANCE, full, zf, 1, LEGS, nil, P)
		expect.truthy(
			(still :: ReceiveContact.BodyInfo).shift.Magnitude > 0.5,
			"a full lunge shifts the hips"
		)
		for _, fps in FPS do
			local _, info = ReceiveContact.body(
				STANCE,
				full,
				zf,
				1,
				LEGS,
				nil,
				P,
				{ shift = Vector3.zero, pose = STANCE },
				1 / fps
			)
			local moved = (info :: ReceiveContact.BodyInfo).shift.Magnitude
			expect.truthy(moved <= P.HipSpeed / fps + 1e-6, `@{fps}: hips moved {moved} in one frame`)
		end
		for _, h in ReceiveContact.HEIGHTS do
			local left = ReceiveContact.zoneDelta({ [h .. "Left"] = 1 }, P)
			local right = ReceiveContact.zoneDelta({ [h .. "Right"] = 1 }, P)
			local m = PoseMath.mirror(left)
			for joint, jp in m do
				local r = right[joint]
				expect.truthy(r ~= nil, `{h}Right has {joint}`)
				expect.near(r.roll or 0, jp.roll or 0, 1e-9, `{h}Right {joint} roll mirrored`)
				expect.near(r.yaw or 0, jp.yaw or 0, 1e-9, `{h}Right {joint} yaw mirrored`)
				expect.near(r.pitch or 0, jp.pitch or 0, 1e-9, `{h}Right {joint} pitch kept`)
			end
		end
	end)

	test(
		"row 23: the body layer at full weight: planted far foot, the near foot steps, inside shoulder down",
		function()
			local base = PoseMath.anklePoints(STANCE, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
			local l0, r0 = shoulders(STANCE)
			local n, maxSlide, maxShift, maxTilt = 0, 0, 0, 0
			for _, x in { -5.3, -4, -2.5, -1, 0, 1, 2.5, 4, 5.3 } do
				for _, y in { -1.8, -0.9, 0, 0.9, 1.8 } do
					for _, z in { -2.5, 0, 2.5 } do
						local d = Vector3.new(x, y, z)
						local out, info, b = bodyFor(d, 1)
						local i = info :: ReceiveContact.BodyInfo
						n += 1
						local got = PoseMath.anklePoints(out, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
						for _, side in { "Left", "Right" } do
							local want = (i.feet :: any)[side] :: Vector3
							expect.truthy(
								((got :: any)[side] - want).Magnitude <= 0.03, -- R-023's sole tolerance
								`{d} {side}: the leg reaches its planted point ({((got :: any)[side] - want).Magnitude})`
							)
							expect.near(
								((got :: any)[side] :: Vector3).Y,
								((base :: any)[side] :: Vector3).Y,
								0.03,
								`{d} {side}: the sole stays on the floor at w 1`
							)
							if side ~= i.near then
								local move = (want - (base :: any)[side]) * Vector3.new(1, 0, 1)
								expect.truthy(
									move.Magnitude <= P.SlideMax + 1e-6,
									`{d} {side}: the far foot slides <= SlideMax ({move.Magnitude})`
								)
								maxSlide = math.max(maxSlide, move.Magnitude)
							end
						end
						expect.truthy(i.shift.Y <= 1e-9, `{d}: the hips never rise`)
						expect.truthy(i.shift.Y >= -P.DropMax - 1e-9, `{d}: the drop <= DropMax`)
						if math.abs(x) > 0.5 then
							expect.truthy(
								math.sign(i.shift.X) == math.sign(x),
								`{d}: the hips go toward the ball`
							)
							expect.equal(
								i.near,
								if x > 0 then "Right" else "Left",
								`{d}: the near foot is the ball's side`
							)
							local l, r = shoulders(out)
							expect.truthy(
								math.sign(((l + r) / 2 - (l0 + r0) / 2).X) == math.sign(x),
								`{d}: the shoulders move toward the ball`
							)
							local inside, outside = if x > 0 then r else l, if x > 0 then l else r
							local tilt = math.deg(
								math.atan2(
									outside.Y - inside.Y,
									Vector3.new(r.X - l.X, 0, r.Z - l.Z).Magnitude
								)
							)
							expect.truthy(tilt > 0, `{d}: the inside shoulder is the lower one ({tilt})`)
							if math.abs(b.lunge.X) >= P.LungeReach - 1e-6 and math.abs(y) < 0.5 then
								expect.truthy(
									tilt >= 15 and tilt <= 35,
									`{d}: a full lunge drops the inside shoulder 15-35 deg ({tilt})`
								)
								maxTilt = math.max(maxTilt, tilt)
							end
						end
						maxShift = math.max(maxShift, i.shift.Magnitude)
					end
				end
			end
			print(
				string.format(
					"[ReceiveContact] row 23: %d poses; hips shift up to %.2f, far foot slide up to %.2f, full-lunge shoulder tilt up to %.0f deg",
					n,
					maxShift,
					maxSlide,
					maxTilt
				)
			)
		end
	)

	-- A-253: `forearmOnly` (the live twin) keeps the points the forearm platform meets in play: a ball centre under
	-- HighReceive's soft threshold (HandsY above the root; the row's ball is soft, under DigSpeed). The rest go to the
	-- hands overhead (T-213's rows), so they're counted and printed, not gated.
	local function row24(forearmOnly: boolean?)
		do
			local box, size = TouchMath.receiveBox(ROOT, 1)
			local sweet = ReceiveContact.sweetSpot(ROOT, P)
			local h = size / 2 + Vector3.new(R, R, R)
			local pts: { Vector3 } = {}
			-- A-255 (a): a point on one of the box's faces (where a ball enters it: the touch is always there on the
			-- human's box); the rest are interior (never a real contact)
			local onFace: { [Vector3]: boolean } = {}
			for i = 0, 8 do
				for j = 0, 2 do
					for k = 0, 8 do
						local l = Vector3.new((-1 + i / 4) * h.X, (-1 + j) * h.Y, (-1 + k / 4) * h.Z)
						local pt = box * l
						table.insert(pts, pt)
						onFace[pt] = i == 0 or i == 8 or j ~= 1 or k == 0 or k == 8
					end
				end
			end
			local vIn = Vector3.new(-30, -12, 0)
			local HR = Config.Anim.HighReceive
			local hands = 0
			if forearmOnly then
				expect.truthy(
					vIn.Magnitude < P.DigSpeed,
					"row 24: the row's ball is a soft one (HandsY applies)"
				)
				local kept = {}
				for _, pt in pts do
					if HR.On == 1 and pt.Y - ROOT.Position.Y >= HR.HandsY then
						hands += 1
					else
						table.insert(kept, pt)
					end
				end
				pts = kept
			end
			local armsOnly, withBody, withCheat, worse = 0, 0, 0, 0
			local faces, worseInside, insideNames = 0, 0, {}
			local sumArms, sumBody = 0, 0
			local worstSkew = 0
			for _, pt in pts do
				local d = ROOT:VectorToObjectSpace(pt - sweet)
				local function gapFor(pose: PoseMath.Pose, lean: number): number
					local leaned = ArmReach.lean("Receive", ROOT, pose, pt, RIG, lean, 1)
					local torso = ArmReach.torsoFrame(ROOT, leaned, RIG)
					local target = ReceiveContact.platform(
						pt,
						vIn,
						ReceiveContact.passDir(ROOT, P),
						R,
						pt - ROOT.Position,
						false,
						P
					)
					local solved =
						ArmReach.solvePlatform(torso, leaned, target, RIG, SOFT, P.Proximal, P.Passes)
					local posed = leaned
					for _, side in ArmReach.Arms.Receive do
						local a = solved[side]
						posed = ArmReach.apply(posed, side, a[1], a[2], a[3], a[4], 1)
					end
					return (ArmReach.platformPoint(torso, posed, RIG, P.Proximal) - target).Magnitude
				end
				local g0 = gapFor(STANCE, 0)
				local b = ReceiveContact.budget(d, P)
				local layered = ReceiveContact.body(
					STANCE,
					b,
					ReceiveContact.zonesFor(b, d, P),
					1,
					LEGS,
					nil,
					P
				) :: PoseMath.Pose
				local lr = ReceiveContact.leanReach(P)
				local need = math.clamp(Vector3.new(b.spine.X, 0, b.spine.Z).Magnitude / lr, 0, 1)
				-- R-211: the layer moves both shoulder pivots together (trunk, not one shoulder): the rigid platform's
				-- shared step stays exact on every layered frame
				local leanedL = ArmReach.lean("Receive", ROOT, layered, pt, RIG, P.MaxLean * need, 1)
				for _, q in { layered, leanedL } do
					local skew = ArmReach.pivotSkew(ArmReach.torsoFrame(ROOT, q, RIG), q, RIG)
					worstSkew = math.max(worstSkew, skew)
					expect.truthy(skew <= ArmReach.SkewWarn, `row 24 {d}: pivot skew {skew} <= SkewWarn`)
				end
				local g1 = gapFor(layered, P.MaxLean * need)
				sumArms += g0
				sumBody += g1
				if g0 <= 0.15 then
					armsOnly += 1
				end
				if g1 <= 0.15 then
					withBody += 1
				end
				if g1 <= 0.15 + P.CheatMax then
					withCheat += 1
				end
				local face = not forearmOnly or onFace[pt]
				if face then
					faces += 1
				end
				if g1 > g0 + 0.15 then
					if face then
						worse += 1
					else
						worseInside += 1
						table.insert(
							insideNames,
							string.format("(%.2f, %.2f, %.2f) %.2f -> %.2f", d.X, d.Y, d.Z, g0, g1)
						)
					end
				end
			end
			print(
				string.format(
					"[ReceiveContact] row 24: %d box points (ball centre at the touch; %d more to the hands overhead): platform within 0.15 arms only %d (%.0f %%), with the body layer %d (%.0f %%), + the 0.5 cheat %d (%.0f %%); mean gap %.2f -> %.2f",
					#pts,
					hands,
					armsOnly,
					100 * armsOnly / #pts,
					withBody,
					100 * withBody / #pts,
					withCheat,
					100 * withCheat / #pts,
					sumArms / #pts,
					sumBody / #pts
				)
			)
			expect.truthy(
				withBody > armsOnly * 1.5,
				`the body layer reaches more of the box ({withBody} vs {armsOnly})`
			)
			expect.truthy(sumBody < sumArms * 0.7, "the mean gap shrinks by >= 30 %")
			-- A-255 (a): the live twin counts face points only; the interior ones that move further are printed
			expect.truthy(
				worse <= faces * 0.02,
				`the body layer seldom moves the platform away ({worse} of {faces})`
			)
			if forearmOnly then
				print(
					string.format(
						"[ReceiveContact] row 24 (A-255 (a)): further by > 0.15 on %d of %d face points (bar 2 %%); interior points (not gated) %d: %s",
						worse,
						faces,
						worseInside,
						if #insideNames > 0 then table.concat(insideNames, "; ") else "-"
					)
				)
			end
			print(
				string.format(
					"[ReceiveContact] row 24 (R-211): worst shoulder-pivot skew on the layered frames %.2g",
					worstSkew
				)
			)
		end
	end
	test(
		"row 24: the body layer moves the platform out to the ball (realised reach on the box points)",
		row24
	)
	-- T-244 batch report, the live twin: the same grid on today's box (centre 0.55 ahead / 0.95 up, 3.9 thick). On all
	-- 243 points it fails (Dec 8: within 0.15 arms only 2, with the body layer 14, mean gap 3.53 -> 2.48 = -29.7 %, the
	-- bar >= 30 %); no per-axis budget cap moves it (A-253, each cap x 1.3-2: 2.43-2.52), because the top face's ball
	-- centres sit 3.25 above the sweet spot. Those (117 of 243) are HighReceive's: a soft ball centred >= HandsY above the
	-- root is met by the hands overhead (T-213), never by the forearms. A-253: the twin gates the 126 forearm points
	-- (3.39 -> 1.93, -43 %; within 0.15 arms only 1, with the body layer 12; forearmOnly off: -29.7 %). It still fails the
	-- "seldom further" bar: 3 of 126 (bar 2 %) mid-plane points get 0.37-0.42 further, (+-1.38, 0.26, 0) via any High
	-- share in `body` (Waist-only zones: 0.02; HighY 2.2-3.0 leaves them at 0.60-0.65) and (0, 0.75, 0.85) via the
	-- sit-back's Root shift (without it 0.21). A-255 (a): "seldom further" counts the box's face points only (the touch is
	-- always where the ball enters a face on the human's box; an interior point is never a real contact); those 3 are
	-- interior, printed, no fix in `body`'s High branch for them now.
	test(
		"row 24: the body layer moves the platform out to the ball (realised reach on the box points) (live box)",
		function()
			row24(true)
		end
	)

	test(
		"row 25: the body layer frame by frame at 30 / 60 / 144: hips <= HipSpeed, Root / Waist <= FrameCap, legs <= 720 deg/s",
		function()
			local sweet = ReceiveContact.sweetSpot(ROOT, P)
			-- A-219: the planted hold, as BodyAnimator hands the layer (stepCharacter plants the soles first)
			local HOLD25 = PoseMath.footPlant(STANCE)
			local worstJoint, worstSpeed, worstLeg = 0, 0, 0
			for _, fps in FPS do
				local dt = 1 / fps
				for _, aim in
					{ Vector3.new(0, -0.5, 4.5), Vector3.new(0.5, -1.2, -3), Vector3.new(-1, 0.8, 2) }
				do
					local traj = pathThrough(sweet + aim, Vector3.new(-30, -12, 0))
					local st: ReceiveContact.FrameState = {}
					local prevBody: ReceiveContact.BodyPrev? = nil
					local prevPose: PoseMath.Pose? = nil
					local base: PoseMath.FeetPin? = nil
					local last: { b: ReceiveContact.Budget, zones: ReceiveContact.Zones, bw: number }? = nil
					local sawRelease = false
					for i = 0, math.floor(1.2 * fps) do
						local t = T0 + i * dt
						local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, P)
						-- as BodyAnimator: a prediction that ends (the ball passed) releases over BodyRelease
						if f and f.bw > 1e-4 then
							last = { b = f.b, zones = f.zones, bw = f.bw, gate = f.gate }
						elseif last then
							last.bw = ReceiveContact.releaseStep(last.bw, dt, P)
						end
						local w = if last then last.bw else 0
						local pose = HOLD25
						local out: PoseMath.Pose? = nil
						local info: ReceiveContact.BodyInfo? = nil
						if last and (w > 1e-4 or prevBody ~= nil) then
							base = base
								or PoseMath.anklePoints(HOLD25, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
							out, info = ReceiveContact.body(
								HOLD25,
								last.b,
								last.zones,
								w,
								LEGS,
								base,
								P,
								prevBody,
								dt,
								last.gate
							)
						end
						if info then
							local ii = info :: ReceiveContact.BodyInfo
							if prevBody then
								local v = (ii.shift - (prevBody :: ReceiveContact.BodyPrev).shift).Magnitude
									/ dt
								worstSpeed = math.max(worstSpeed, v)
								expect.truthy(v <= P.HipSpeed + 1e-4, `{aim} @ {fps}: hips {v} studs/s`)
							end
							prevBody = { shift = ii.shift, want = ii.want, pose = ii.pose, w = ii.w }
							pose = out :: PoseMath.Pose
						else
							if last and w <= 1e-4 then
								sawRelease = true -- the layer let go fully (BodyAnimator drops rcBody here)
								last = nil
							end
							prevBody = nil
						end
						if prevPose then
							-- A-219: the legs' bar is in seconds (LegRate 720 deg/s: 24 at 30, 12 at 60, 5 at 144), each
							-- joint's whole turn; the Root / Waist keep FrameCap per axis
							local legBar = ReceiveContact.legBar(dt, P) + 1e-6
							for _, j in
								{ "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" }
							do
								local dd = PoseGuard.jointStep(j, (prevPose :: any)[j], (pose :: any)[j])
								worstLeg = math.max(worstLeg, dd * fps / 60)
								expect.truthy(dd <= legBar, `{aim} @ {fps}: {j} turned {dd} deg in a frame`)
							end
							for _, j in { "Root", "Waist" } do
								local a, c = (prevPose :: any)[j] or {}, (pose :: any)[j] or {}
								for _, ax in { "pitch", "yaw", "roll" } do
									local dd = math.abs((c[ax] or 0) - (a[ax] or 0))
									worstJoint = math.max(worstJoint, dd)
									expect.truthy(
										dd <= P.FrameCap + 1e-6,
										`{aim} @ {fps}: {j} {ax} moved {dd} deg in a frame`
									)
								end
							end
						end
						prevPose = pose
					end
					expect.truthy(
						sawRelease,
						`{aim} @ {fps}: the passing ball's lunge released to 0 inside the run`
					)
				end
			end
			print(
				string.format(
					"[ReceiveContact] row 25: worst hip speed %.1f studs/s, worst Root / Waist step %.1f deg a frame, worst leg %.1f deg a 60-fps frame (30 / 60 / 144)",
					worstSpeed,
					worstJoint,
					worstLeg
				)
			)
		end
	)

	test("row 26: the body layer's wiring", function()
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local function at(needle: string): number
			local i = string.find(src, needle, 1, true)
			expect.truthy(i ~= nil, `has {needle}`)
			return i :: number
		end
		local body = at("pose, torso = rcBodyLayer(st, pose, bodyW, dt, rcP, feetBase), nil")
		local lean =
			at("else ArmReach.lean(mode, st.source:rootCFrame(), pose, rcTarget or ball, rig, leanDeg, w)")
		local solve = at("ArmReach.solvePlatform(t, pose, rcTarget")
		expect.truthy(body < lean and lean < solve, "body layer, then the lean, then the platform solve")
		at(
			"\t\trcP,\n\t\tbody.prev,\n\t\tdt,\n\t\tbody.gate\n\t)" -- A-216 item 3: the gate reaches the step lift
		)
		at("bodyW = body.bw * ReceiveContact.bodyWeight(now, hit.at, dt, rcP)")
		at("leanDeg = rcP.MaxLean * need")
		local list = fs.readFile("src/shared/TuneList.luau")
		for _, k in { "LungeHip", "DropMax", "StepOut", "LegFlat", "BodyRelease", "StepReach" } do
			expect.truthy(string.find(list, `"Anim.ReceiveContact.{k}"`, 1, true) ~= nil, `{k} listed`)
		end
	end)

	-- Q-147: the T-202 part 2b Studio balls, offline. Each is launched 18 ahead / 5 up of the root and passes
	-- root + (side, y, 1.4 ahead) 1 s later (g = Ball.Gravity, no drag), driven frame by frame as BodyAnimator does
	-- (frame -> body -> lean -> solvePlatform -> apply). `yaw` turns the root (face-camera); `worldAim` places the balls
	-- off the un-turned root, as the Studio harness did while ShiftLock's face-camera had turned the character.
	type Drive = {
		rootX: number, -- the Root offset's sideways move from the Stance's (root-local) at the predicted contact
		maxAbsX: number, -- the largest |sideways move| over the run
		feetMove: number, -- the largest ankle move from the Stance's over the run (both feet)
		gapOn: number, -- platform point -> ball centre at the predicted contact, body layer on
		gapOff: number, -- the same with the platform only (Anim.Reach.Lean, no body layer)
		delta: Vector3, -- the whole Root offset move at the predicted contact
		trunkYaw: number, -- T-205: deg, the chest's flat forward vs the root's look at the predicted contact (+ = toward +X)
		chestArms: number, -- T-205: deg, flat angle between the chest's forward and shoulders' mid -> platform point
		ankleDZ: number, -- T-205: |left - right| ankle depth along the root's look at the predicted contact
		worstDZ: number, -- T-205: the largest |left - right| ankle depth over the run, minus the Stance's own
		hipsY: number, -- the Root offset's vertical move at the predicted contact
	}
	local function drive(side: number, y: number, fps: number, yaw: number, worldAim: boolean): Drive
		local root = ROOT * CFrame.Angles(0, math.rad(yaw), 0)
		local aimRoot = if worldAim then ROOT else root
		local p0 = aimRoot * Vector3.new(side / 2, 5, -18)
		local target = aimRoot * Vector3.new(side, y, -1.4)
		local traj = Trajectory.new(p0, (target - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
		local dt = 1 / fps
		local base = PoseMath.anklePoints(STANCE, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
		local s0 = (STANCE.Root :: any).offset or Vector3.zero
		local function gap(
			pose: PoseMath.Pose,
			lean: number,
			f: ReceiveContact.FrameOut,
			ball: Vector3
		): (number, number, number)
			local leaned = ArmReach.lean("Receive", root, pose, f.target, RIG, lean, f.w)
			local torso = ArmReach.torsoFrame(root, leaned, RIG)
			local solved = ArmReach.solvePlatform(torso, leaned, f.target, RIG, SOFT, P.Proximal, P.Passes)
			local posed = leaned
			for _, s in ArmReach.Arms.Receive do
				local a = solved[s]
				posed = ArmReach.apply(posed, s, a[1], a[2], a[3], a[4], f.w)
			end
			local plat = ArmReach.platformPoint(torso, posed, RIG, P.Proximal)
			local chest = Vector3.new(torso.LookVector.X, 0, torso.LookVector.Z)
			local look = Vector3.new(root.LookVector.X, 0, root.LookVector.Z)
			local yawDeg = math.deg(math.atan2(chest:Cross(look).Y, chest:Dot(look)))
			local mid = (ArmReach.shoulderPos("Left", torso, RIG) + ArmReach.shoulderPos("Right", torso, RIG))
				/ 2
			local toArms = plat - mid
			local arms = angle(chest, Vector3.new(toArms.X, 0, toArms.Z))
			return (plat - ball).Magnitude, yawDeg, arms
		end
		local st: ReceiveContact.FrameState = {}
		local prev: ReceiveContact.BodyPrev? = nil
		local out: Drive = {
			rootX = 0,
			maxAbsX = 0,
			feetMove = 0,
			gapOn = math.huge,
			gapOff = math.huge,
			delta = Vector3.zero,
			trunkYaw = 0,
			chestArms = 0,
			ankleDZ = 0,
			worstDZ = 0,
			hipsY = 0,
		}
		local dz0 = math.abs((base :: any).Left.Z - (base :: any).Right.Z)
		local bestDt = math.huge
		for i = 0, math.floor(1.1 * fps) do
			local t = T0 + i * dt
			local f = ReceiveContact.frame(st, traj, t, dt, root, R, P)
			if f then
				local pose, info =
					ReceiveContact.body(STANCE, f.b, f.zones, f.bw, LEGS, base, P, prev, dt, f.gate)
				prev = if info
					then { shift = info.shift, want = info.want, pose = info.pose, w = info.w }
					else nil
				local delta = (((pose.Root :: any) or {}).offset or Vector3.zero) - s0
				out.maxAbsX = math.max(out.maxAbsX, math.abs(delta.X))
				local feet = PoseMath.anklePoints(pose, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
				for _, s in { "Left", "Right" } do
					out.feetMove = math.max(out.feetMove, ((feet :: any)[s] - (base :: any)[s]).Magnitude)
				end
				local dz = math.abs((feet :: any).Left.Z - (feet :: any).Right.Z)
				out.worstDZ = math.max(out.worstDZ, dz - dz0) -- never more staggered than the Stance
				-- the frame nearest the predicted contact: the layer's design point
				if math.abs(t - f.tc) < bestDt and f.w > 1e-3 then
					bestDt = math.abs(t - f.tc)
					local ball = Trajectory.positionAt(traj, t)
					local lr = ReceiveContact.leanReach(P)
					local need = math.clamp(Vector3.new(f.b.spine.X, 0, f.b.spine.Z).Magnitude / lr, 0, 1)
					out.rootX, out.delta = delta.X, delta
					out.gapOn, out.trunkYaw, out.chestArms = gap(pose, P.MaxLean * need, f, ball)
					out.gapOff = gap(STANCE, Config.Anim.Reach.Lean, f, ball)
					out.ankleDZ = dz
					out.hipsY = delta.Y
				end
			end
		end
		return out
	end
	local STUDIO_BALLS = {
		{ "left-low", -2.5, -1.2 },
		{ "centre-low", 0, -1.2 },
		{ "right-low", 2.5, -1.2 },
		{ "left-waist", -2.5, 0.2 },
		{ "centre-waist", 0, 0.2 },
		{ "right-waist", 2.5, 0.2 },
		{ "left-high", -2.5, 1.8 },
		{ "centre-high", 0, 1.8 },
		{ "right-high", 2.5, 1.8 },
		{ "wide-right-waist", 3.8, 0.2 },
	}

	test(
		"row 27 (Q-147): the Studio balls: centre balls stay centred, left mirrors right, the layer never widens the gap, the root's own frame",
		function()
			local lines = {}
			for _, fps in FPS do
				local got: { [string]: Drive } = {}
				for _, ball in STUDIO_BALLS do
					local name, side, y = ball[1] :: string, ball[2] :: number, ball[3] :: number
					local d = drive(side, y, fps, 0, false)
					got[name] = d
					expect.truthy(d.gapOn < math.huge, `{name} @ {fps}: reached for`)
					if side == 0 then
						expect.truthy(d.maxAbsX <= 0.02, `{name} @ {fps}: no sideways hip move ({d.maxAbsX})`)
						expect.truthy(
							d.feetMove <= 0.03,
							`{name} @ {fps}: both feet stay planted ({d.feetMove})`
						)
					end
					expect.truthy(
						d.gapOn <= d.gapOff + 0.02, -- A-197: never worse (0.02 = the 5-pass solve's noise)
						`{name} @ {fps}: the layer doesn't widen the gap ({d.gapOn} vs {d.gapOff})`
					)
					-- a root turned 40 deg (face-camera) with its balls in its own frame: the same body, the same gap
					local turned = drive(side, y, fps, 40, false)
					expect.truthy(
						-- <= 0.01 stud (the gap's own bound below): the 40-deg run differs by float noise only, which the
						-- drop / step bisections (6 halvings) can turn into a few thousandths (T-205: 0.004 at 144 fps)
						(turned.delta - d.delta).Magnitude <= 0.01,
						`{name} @ {fps}: the turned root moves the same ({turned.delta} vs {d.delta})`
					)
					expect.near(
						turned.gapOn,
						d.gapOn,
						0.01,
						`{name} @ {fps}: the turned root's gap (the 5-pass solve is iterative)`
					)
					if fps == 60 then
						table.insert(
							lines,
							string.format("%s %+.2f / %.2f -> %.2f", name, d.rootX, d.gapOff, d.gapOn)
						)
					end
				end
				for _, h in { "low", "waist", "high" } do
					local l, r = got["left-" .. h], got["right-" .. h]
					expect.truthy(
						math.abs(l.rootX + r.rootX) <= 0.05, -- A-197: |L| = |R| +- 0.05
						`{h} @ {fps}: left mirrors right ({l.rootX} vs {r.rootX})`
					)
					-- A-197 / T-205: the High share trades sideways hip shift for height (the arms take the rest)
					local bar = if h == "high" then 0.25 else 0.5
					expect.truthy(
						l.rootX < -bar and r.rootX > bar,
						`{h} @ {fps}: the hips go toward the ball ({l.rootX} / {r.rootX}, bar {bar})`
					)
				end
			end
			-- the Studio session's framing: balls aimed off the un-turned root while the character faced 40 deg away
			local skew = drive(0, 0.2, 60, 40, true)
			expect.truthy(
				math.abs(skew.rootX) >= 0.3,
				`a world-aimed centre ball at a turned root reads as a side ball ({skew.rootX})`
			)
			print(
				"[ReceiveContact] row 27 @ 60 (root X at tc / gap off -> on): "
					.. table.concat(lines, "; ")
					.. string.format("; world-aimed centre at a 40-deg-turned root: root X %+.2f", skew.rootX)
			)
			-- A-197: a ball at the sweet spot's depth and height >= WaistY: no drop, no fore / aft shift (no move at all)
			for _, up in { 0, 0.8, 1.6 } do
				local dh = Vector3.new(0, P.WaistY - P.Up + up, 0)
				local bh = ReceiveContact.budget(dh, P)
				local outH =
					ReceiveContact.body(STANCE, bh, ReceiveContact.zonesFor(bh, dh, P), 1, LEGS, nil, P)
				local moved = ((outH.Root :: any).offset or Vector3.zero)
					- ((STANCE.Root :: any).offset or Vector3.zero)
				expect.truthy(
					moved.Magnitude <= 1e-6,
					`{dh}: a ball at the sweet-spot depth moves the hips ({moved})`
				)
			end
		end
	)

	-- T-205 (human 4:15 PM Dec 5): the chest keeps facing the root's look (the camera with ShiftLock), the arms aim, the
	-- legs move; a square deep lean (both ankles at one depth along the look), not a staggered step. A-197: high balls
	-- go up, not down.
	test(
		"row 28 (T-205): square receive body: chest on the root's look, arms never opposite, feet at one depth, high balls no drop",
		function()
			local lines = {}
			local bad = {}
			local function check(ok: boolean, msg: string)
				if not ok then
					table.insert(bad, msg)
				end
			end
			for _, fps in FPS do
				for _, ball in STUDIO_BALLS do
					local name, side, y = ball[1] :: string, ball[2] :: number, ball[3] :: number
					local d = drive(side, y, fps, 0, false)
					check(
						math.abs(d.trunkYaw) <= 10,
						`{name} @ {fps}: the chest faces the root's look ({d.trunkYaw} deg)`
					)
					check(
						d.chestArms <= 90,
						`{name} @ {fps}: the arms point the chest's way ({d.chestArms} deg)`
					)
					check(
						d.worstDZ <= 0.15,
						`{name} @ {fps}: the feet stay at one depth (worst {d.worstDZ} past the Stance's)`
					)
					if side ~= 0 then
						check(d.ankleDZ <= 0.15, `{name} @ {fps}: a side lunge stands square ({d.ankleDZ})`)
					end
					if fps == 60 then
						table.insert(
							lines,
							string.format(
								"| %s | %+.1f | %.0f | %.2f | %.2f -> %.2f | %+.2f / %+.2f |",
								name,
								d.trunkYaw,
								d.chestArms,
								d.ankleDZ,
								d.gapOff,
								d.gapOn,
								d.rootX,
								d.hipsY
							)
						)
					end
				end
			end
			print(
				"[ReceiveContact] row 28 @ 60 (ball | trunk yaw | chest-arms | ankle dZ | gap off -> on | hips X / Y):\n"
					.. table.concat(lines, "\n")
			)
			-- A-197: contacts really in the High zone (the Studio "high" balls meet the sweet spot's height at tc: High
			-- weight 0.16) go up, not down: no hip drop at any side, the trunk not folded forward, the chest square
			local hiLines = {}
			-- the trunk's fold: how far its up axis tips toward the root's look (the Stance's own forward lean is the bar)
			local function fold(pose: PoseMath.Pose): number
				return ArmReach.torsoFrame(ROOT, pose, RIG).UpVector:Dot(ROOT.LookVector)
			end
			local stanceFold = fold(STANCE)
			for _, x in { -2.5, -1.5, -0.75, 0, 0.75, 1.5, 2.5 } do
				for _, up in { 0, 0.5 } do
					local dh = Vector3.new(x, P.HighY - P.Up + up, 0)
					local bh = ReceiveContact.budget(dh, P)
					local zh = ReceiveContact.zonesFor(bh, dh, P)
					local hw = (zh.HighLeft or 0) + (zh.HighCentre or 0) + (zh.HighRight or 0)
					check(hw >= 0.99, `{dh}: in the High zone ({hw})`)
					local outH = ReceiveContact.body(STANCE, bh, zh, 1, LEGS, nil, P)
					local moved = ((outH.Root :: any).offset or Vector3.zero)
						- ((STANCE.Root :: any).offset or Vector3.zero)
					check(moved.Y >= -0.02, `{dh}: a high ball doesn't drop the hips ({moved.Y})`)
					local torso = ArmReach.torsoFrame(ROOT, outH, RIG)
					local look = ROOT.LookVector
					local yawDeg = math.deg(
						math.atan2(
							Vector3.new(torso.LookVector.X, 0, torso.LookVector.Z):Cross(look).Y,
							Vector3.new(torso.LookVector.X, 0, torso.LookVector.Z):Dot(look)
						)
					)
					check(math.abs(yawDeg) <= 10, `{dh}: the chest stays square ({yawDeg})`)
					-- upright or slightly back: never folded further forward than the Stance
					local f = fold(outH)
					check(
						f <= stanceFold + 1e-3,
						`{dh}: the trunk isn't folded forward ({f} vs the Stance's {stanceFold})`
					)
					if up == 0 then
						table.insert(
							hiLines,
							string.format("x %+.2f: hips %+.2f / %+.2f, fold %.2f", x, moved.X, moved.Y, f)
						)
					end
				end
			end
			print(
				string.format("[ReceiveContact] row 28 high zone (Stance fold %.2f): ", stanceFold)
					.. table.concat(hiLines, "; ")
			)
			expect.truthy(#bad == 0, `{#bad} failed: ` .. table.concat(bad, "; "))
		end
	)

	-- T-202 part 2c (6:17 PM PST Dec 5: the own buffered press fires at the box entry, ActionController stepBuffers):
	-- the 10 Studio balls with a press armed before the ball arrives, frame by frame at 30 / 60 / 144. The touch fires on
	-- the first frame whose drawn move touches the receive box (receiveSweepFraction, no tolerance: the client's own
	-- test); the gap is measured on that frame (the live grid's contact frame), with entryT from entryTime vs the
	-- closest approach.
	type TouchDrive = { gap: number, tcErr: number, lead: number, touchT: number }
	-- `who` (item 12): the entry window by ReceiveContact.entryWindow (own = armed for the whole drive); nil = useEntry
	local function driveTouch(
		side: number,
		y: number,
		fps: number,
		useEntry: boolean,
		who: ReceiveContact.EntryWho?
	): TouchDrive
		local root = ROOT
		local p0 = root * Vector3.new(side / 2, 5, -18)
		local target = root * Vector3.new(side, y, -1.4)
		local traj = Trajectory.new(p0, (target - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
		local dt = 1 / fps
		local base = PoseMath.anklePoints(STANCE, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
		local st: ReceiveContact.FrameState = {}
		local prev: ReceiveContact.BodyPrev? = nil
		local out: TouchDrive = { gap = math.huge, tcErr = math.huge, lead = 0, touchT = math.huge }
		local closeT = (ReceiveContact.predict(traj, T0, ReceiveContact.sweetSpot(root, P), P) :: any).tc
		local lastTc: number? = nil
		local lastF: ReceiveContact.FrameOut? = nil
		local lastPose: PoseMath.Pose? = nil
		for i = 0, math.floor(1.3 * fps) do
			local t = T0 + i * dt
			local window = if who
				then ReceiveContact.entryWindow(who, P.Horizon, P.Horizon)
				elseif useEntry then P.Horizon
				else nil
			local entryT = if window
				then ReceiveContact.entryTime(traj, t, root, 1, window, P.ScanStep)
				else nil
			local f = ReceiveContact.frame(st, traj, t, dt, root, R, P, entryT)
			local pose = STANCE
			if f then
				local posed, info =
					ReceiveContact.body(STANCE, f.b, f.zones, f.bw, LEGS, base, P, prev, dt, f.gate)
				prev = if info
					then { shift = info.shift, want = info.want, pose = info.pose, w = info.w }
					else nil
				pose = posed
			end
			local a = Trajectory.positionAt(traj, t - dt)
			local b = Trajectory.positionAt(traj, t)
			local fr = if i > 0 then TouchMath.receiveSweepFraction(a, b, root, 1, 0) else nil
			if fr then
				-- the touch frame: the press fires now; the pose shown is this frame's
				local touchT = t - dt + fr * dt
				out.touchT = touchT
				out.lead = closeT - touchT
				out.tcErr = if lastTc then math.abs(lastTc - touchT) else math.huge
				local ff = f or lastF
				if ff then
					local lr = ReceiveContact.leanReach(P)
					local need = math.clamp(Vector3.new(ff.b.spine.X, 0, ff.b.spine.Z).Magnitude / lr, 0, 1)
					local use = if f then pose else (lastPose or STANCE)
					local leaned = ArmReach.lean("Receive", root, use, ff.target, RIG, P.MaxLean * need, ff.w)
					local torso = ArmReach.torsoFrame(root, leaned, RIG)
					local solved =
						ArmReach.solvePlatform(torso, leaned, ff.target, RIG, SOFT, P.Proximal, P.Passes)
					local posed = leaned
					for _, s in ArmReach.Arms.Receive do
						local q = solved[s]
						posed = ArmReach.apply(posed, s, q[1], q[2], q[3], q[4], ff.w)
					end
					out.gap = (ArmReach.platformPoint(torso, posed, RIG, P.Proximal) - b).Magnitude
				end
				return out
			end
			if f then
				lastTc, lastF, lastPose = f.tc, f, pose
			end
		end
		return out
	end

	test(
		"row 29 (T-202 part 2c): an armed press's box entry is the contact: the gap on the real touch frame",
		function()
			local lines = {}
			local bad = {}
			local better = 0
			for _, fps in FPS do
				local dt = 1 / fps
				for _, ball in STUDIO_BALLS do
					local name, side, y = ball[1] :: string, ball[2] :: number, ball[3] :: number
					local on = driveTouch(side, y, fps, true)
					local off = driveTouch(side, y, fps, false)
					if on.touchT == math.huge then
						table.insert(bad, `{name} @ {fps}: never touched the box`)
						continue
					end
					-- the pose's contact is the touch (the last frame before it predicted it within a frame)
					if on.tcErr > dt + 1e-6 then
						table.insert(bad, `{name} @ {fps}: tc {on.tcErr} s off the touch`)
					end
					-- inside the sideways budget (|side| <= 2.5): never wider. The wide ball (3.8) is past it: at the entry it
					-- sits ~0.7 higher than at the closest approach, where the High share trades sideways reach for height
					-- (T-205), so the platform falls a little further short; printed, not gated (Q-146's lever, not timing).
					if math.abs(side) <= 2.5 then
						if on.gap > off.gap + 0.02 then
							table.insert(
								bad,
								`{name} @ {fps}: the entry widens the touch-frame gap ({off.gap} -> {on.gap})`
							)
						end
						if on.gap < off.gap - 0.1 then
							better += 1
						end
					end
					if fps == 60 then
						table.insert(
							lines,
							string.format(
								"| %s | %.3f | %.2f | %.2f | %.3f |",
								name,
								on.lead,
								off.gap,
								on.gap,
								on.tcErr
							)
						)
					end
				end
			end
			print(
				"[ReceiveContact] row 29 @ 60 (ball | closest - entry s | touch-frame gap closest -> entry | tc err s):\n"
					.. table.concat(lines, "\n")
			)
			expect.truthy(#bad == 0, `{#bad} failed: ` .. table.concat(bad, "; "))
			-- 9 in-budget balls x 3 frame rates: the entry closes the touch-frame gap by >= 0.1 on nearly all of them
			expect.truthy(
				better >= 24,
				`the entry closes the touch-frame gap ({better} of 27 ball-fps pairs by >= 0.1)`
			)
		end
	)

	test(
		"row 30 (T-202 part 2c): entryTime = the client's own box test; the own armed press is wired (bots: row 36)",
		function()
			-- truth: 0.1 ms chords of the drawn path through TouchMath.receiveSweepFraction (no tolerance)
			local function truth(traj: Trajectory.Trajectory, from: number, window: number): number?
				local step = 1e-4
				local prev = Trajectory.positionAt(traj, from)
				if TouchMath.receiveSweepFraction(prev, prev, ROOT, 1, 0) then
					return from
				end
				for i = 1, math.ceil(window / step) do
					local t = from + i * step
					local pos = Trajectory.positionAt(traj, t)
					local fr = TouchMath.receiveSweepFraction(prev, pos, ROOT, 1, 0)
					if fr then
						return t - step + fr * step
					end
					prev = pos
				end
				return nil
			end
			local n = 0
			for _, ball in STUDIO_BALLS do
				local side, y = ball[2] :: number, ball[3] :: number
				local p0 = ROOT * Vector3.new(side / 2, 5, -18)
				local target = ROOT * Vector3.new(side, y, -1.4)
				local traj = Trajectory.new(p0, (target - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
				for _, fps in FPS do
					local now = T0 + 0.5 + 1 / fps -- a frame start half a second out
					local want = truth(traj, now, P.Horizon) :: number
					local got = ReceiveContact.entryTime(traj, now, ROOT, 1, P.Horizon, P.ScanStep)
					expect.truthy(got ~= nil and want ~= nil, `{ball[1]} @ {fps}: an entry`)
					expect.near(
						got :: number,
						want,
						2e-3,
						`{ball[1]} @ {fps}: the entry (within 2 ms of the 0.1 ms sweep)`
					)
					-- a window that ends before the entry (the arm runs out first): none
					expect.equal(
						ReceiveContact.entryTime(traj, now, ROOT, 1, want - now - 0.02, P.ScanStep),
						nil,
						`{ball[1]} @ {fps}: no entry after the arm's window`
					)
					-- the ball already in the box: now
					expect.equal(
						ReceiveContact.entryTime(traj, want + 0.005, ROOT, 1, P.Horizon, P.ScanStep),
						want + 0.005
					)
					n += 1
				end
			end
			expect.equal(n, 30, "10 balls x 3 frame rates")
			-- bad input: nil, never an error
			local traj = pathThrough(ReceiveContact.sweetSpot(ROOT, P), Vector3.new(-30, -5, 0))
			expect.equal(ReceiveContact.entryTime(traj, 0 / 0, ROOT, 1, 1, P.ScanStep), nil, "NaN now")
			expect.equal(ReceiveContact.entryTime(traj, T0, ROOT, 1, -1, P.ScanStep), nil, "negative window")
			expect.truthy(
				ReceiveContact.entryTime(traj, T0, ROOT, 1, 1, 0 / 0) ~= nil,
				"NaN step falls back to 1 ms"
			)
			-- the wiring: the local player's armed receive (bots since item 12, row 36; remote humans none)
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local function has(needle: string)
				expect.truthy(string.find(src, needle, 1, true) ~= nil, `BodyAnimator has {needle}`)
			end
			-- R-212: read once per frame (the pre-start's exit shares it)
			has("local ownArmedLeft = if isLocal then ActionController:GetArmedReceiveLeft() else nil")
			has("ReceiveContact.entryWindow(armed.who, armed.left, rcP.Horizon)") -- item 12: own = min(Horizon, left)
			has("\t\t\t\t\trcP,\n\t\t\t\t\tentryT,\n") -- A-212: then the stance
			local gate = string.find(src, "if isLocal then\n\t\tlocal left = ownArmedLeft", 1, true)
			expect.truthy(gate ~= nil, "the armed entry is read for the local player only")
			local ac = fs.readFile("src/client/Controllers/ActionController.luau")
			expect.truthy(
				string.find(ac, "return math.max(r.expires - GameClock.localNow(), 0)", 1, true) ~= nil,
				"GetArmedReceiveLeft = the arm's time left"
			)
		end
	)

	-- T-202 part 2c item 6: the contact key on time for our armed receive
	local KEY_T = PoseMath.shotOffset(
		Config.Anim.OneShots.Receive.Keys[2].t,
		Config.Anim.OneShots.Receive.Duration,
		Config.Anim.OneShots.Receive.Duration
	)

	test(
		"row 31 (T-202 part 2c item 6): the pre-started Receive shot's contact key lands on the touch frame",
		function()
			local bad = {}
			local lines = {}
			local n = 0
			for _, fps in FPS do
				local dt = 1 / fps
				for _, ball in STUDIO_BALLS do
					local name, side, y = ball[1] :: string, ball[2] :: number, ball[3] :: number
					local p0 = ROOT * Vector3.new(side / 2, 5, -18)
					local target = ROOT * Vector3.new(side, y, -1.4)
					local traj = Trajectory.new(p0, (target - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
					local st: ReceiveContact.FrameState = {}
					local start: number? = nil
					local pre: number? = nil
					local touched = false
					for i = 0, math.floor(1.3 * fps) do
						local t = T0 + i * dt
						-- the touch: the first frame whose drawn move touches the box (the client's own test)
						local a = Trajectory.positionAt(traj, t - dt)
						local b = Trajectory.positionAt(traj, t)
						local fr = if i > 0 then TouchMath.receiveSweepFraction(a, b, ROOT, 1, 0) else nil
						if fr then
							touched = true
							local touchT = t - dt + fr * dt
							if not start then
								table.insert(bad, `{name} @ {fps}: no pre-start before the touch`)
								break
							end
							local err = (start :: number) + KEY_T - touchT
							if math.abs(err) > dt + 1e-6 then
								table.insert(bad, `{name} @ {fps}: the contact key {err} s off the touch`)
							end
							if not ReceiveContact.keepPrestart(pre, t, P) then
								table.insert(bad, `{name} @ {fps}: the touch doesn't keep the shot`)
							end
							if fps == 60 then
								table.insert(lines, string.format("%s %+.3f", name, err))
							end
							n += 1
							break
						end
						-- a pre-started shot is first drawn on the next frame: its clock is never negative there
						if start and t - (start :: number) < -1e-9 then
							table.insert(
								bad,
								`{name} @ {fps}: shot clock {t - (start :: number)} on a drawn frame`
							)
						end
						local entryT = ReceiveContact.entryTime(traj, t, ROOT, 1, P.Horizon, P.ScanStep)
						local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, P, entryT)
						if f and entryT and not start then
							local s0 = ReceiveContact.prestartAt(f.tc, t, KEY_T, dt)
							if s0 then
								start, pre = s0, f.tc
							end
						end
					end
					if not touched then
						table.insert(bad, `{name} @ {fps}: never touched the box`)
					end
				end
			end
			print("[ReceiveContact] row 31 @ 60 (contact key - touch, s): " .. table.concat(lines, "; "))
			expect.truthy(#bad == 0, `{#bad} failed: ` .. table.concat(bad, "; "))
			expect.equal(n, 30, "10 balls x 3 frame rates")
		end
	)

	test("row 32 (T-202 part 2c item 6): prestartAt / keepPrestart tables and the wiring", function()
		local now = T0
		for _, fps in FPS do
			local dt = 1 / fps
			expect.equal(ReceiveContact.prestartAt(nil, now, KEY_T, dt), nil, "no contact")
			expect.equal(ReceiveContact.prestartAt(0 / 0, now, KEY_T, dt), nil, "NaN tc")
			expect.equal(ReceiveContact.prestartAt(now + 0.04, 0 / 0, KEY_T, dt), nil, "NaN now")
			expect.equal(ReceiveContact.prestartAt(now + 0.04, now, -1, dt), nil, "negative key")
			expect.equal(
				ReceiveContact.prestartAt(now - 0.001, now, KEY_T, dt),
				nil,
				"the contact has passed"
			)
			expect.equal(ReceiveContact.prestartAt(now + KEY_T + 0.001, now, KEY_T, dt), nil, "not due yet")
			expect.near(
				ReceiveContact.prestartAt(now + KEY_T, now, KEY_T, dt) :: number,
				now,
				1e-9,
				"due now"
			)
			-- due a part of a frame ago (the frame grid): the exact start, the key on the contact
			local tc = now + KEY_T - 0.4 * dt
			expect.near(ReceiveContact.prestartAt(tc, now, KEY_T, dt) :: number, tc - KEY_T, 1e-9, "exact")
			-- a late arm (contact 1 ms out): the ramp joins one frame in, never further
			expect.near(
				ReceiveContact.prestartAt(now + 0.001, now, KEY_T, dt) :: number,
				now - dt,
				1e-9,
				"late"
			)
		end
		expect.truthy(ReceiveContact.keepPrestart(now, now + P.PrestartKeep - 1e-6, P), "inside the keep")
		expect.truthy(
			ReceiveContact.keepPrestart(now, now - P.PrestartKeep + 1e-6, P),
			"early inside the keep"
		)
		expect.truthy(not ReceiveContact.keepPrestart(now, now + P.PrestartKeep + 1e-3, P), "past the keep")
		expect.truthy(not ReceiveContact.keepPrestart(nil, now, P), "not pre-started")
		expect.truthy(not ReceiveContact.keepPrestart(0 / 0, now, P), "NaN")
		-- the wiring
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local function has(needle: string)
			expect.truthy(string.find(src, needle, 1, true) ~= nil, `BodyAnimator has {needle}`)
		end
		has('if entryT and armed and armed.who == "own" and not (shot and shot.name == "Receive") then') -- own press only
		has("ReceiveContact.prestartAt(tcLive, now, receiveKeyT(), dt)")
		has('startOneShot(st, "Receive", now - start, nil, nil, tcLive)')
		has('if not (name == "Receive" and keepReceive(st, frames)) then') -- the touch keeps the shot
		has("local reachMode = if pre then nil else ArmReach.modeForShot(name)") -- no reach hit at the pre-start
		has("if not ownSpike and not pre then") -- no hold at the pre-start
		has('st.reachHit = { at = now, mode = "Receive", w0 = st.reachW, pos = nil }') -- the touch arms the reach
	end)

	-- T-202 part 2c item 7: the renderer's frame order around an armed receive of a Studio ball. Frame i: the ball is
	-- drawn at t_i with the ask the body published on frame i - 1 (BodyAnimator runs after the draw); if the drawn move
	-- touched the box the touch fires, the path is swapped and the ball redrawn in the same frame (RedrawNow); then the
	-- body publishes for the next frame. After the touch the frames go on along the outgoing path.
	local RECONCILE: number = Config.Ball.ReconcileTime
	type NudgeDrive = {
		touched: boolean,
		gap: Vector3, -- the body's ask on the touch frame
		before: Vector3, -- the nudge drawn on the touch frame (old path)
		after: Vector3, -- and after the path swap + redraw in that frame
		early: number, -- the largest nudge drawn before tc - CheatLead - one frame
		peak: number, -- the largest nudge drawn at all
		grew: number, -- the largest growth of the nudge from one frame to the next after the touch
		sideAt: number, -- the sideways part at the first frame >= SideTime after the touch
		lateMax: number, -- the largest nudge from ReconcileTime after the touch on
	}
	local function driveNudge(side: number, y: number, fps: number): NudgeDrive
		local root = ROOT
		local p0 = root * Vector3.new(side / 2, 5, -18)
		local target = root * Vector3.new(side, y, -1.4)
		local traj = Trajectory.new(p0, (target - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
		local dt = 1 / fps
		local base = PoseMath.anklePoints(STANCE, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
		local st: ReceiveContact.FrameState = {}
		local prev: ReceiveContact.BodyPrev? = nil
		local n = ReceiveContact.newNudge()
		local out: NudgeDrive = {
			touched = false,
			gap = Vector3.zero,
			before = Vector3.zero,
			after = Vector3.zero,
			early = 0,
			peak = 0,
			grew = 0,
			sideAt = math.huge,
			lateMax = 0,
		}
		local ask: ReceiveContact.Ask? = nil
		local touchAt: number? = nil
		for i = 0, math.floor(1.3 * fps) do
			local t = T0 + i * dt
			-- the draw (BallRenderer.render)
			if ask then
				ReceiveContact.nudgeSource(n, ask.key, ask.gap, ask.tc)
			else
				ReceiveContact.nudgeSource(n, nil, nil, nil)
			end
			local vel = Trajectory.velocityAt(traj, t)
			local drawn = ReceiveContact.nudgeStep(n, traj, t, dt, t, true, vel, 10, RECONCILE, P)
			out.peak = math.max(out.peak, drawn.Magnitude)
			local tcNow = st.tc
			if tcNow == nil or t < tcNow - P.CheatLead - dt - 1e-9 then
				out.early = math.max(out.early, drawn.Magnitude)
			end
			-- the touch (ActionController's buffer, bound after the draw)
			local a = Trajectory.positionAt(traj, t - dt)
			local b = Trajectory.positionAt(traj, t)
			local fr = if i > 0 then TouchMath.receiveSweepFraction(a, b, root, 1, 0) else nil
			if fr then
				touchAt = t
				out.touched = true
				out.gap = if ask then ask.gap else Vector3.zero
				out.before = drawn
				break
			end
			-- the body (BodyAnimator, after the draw): frame -> body -> lean -> platform solve -> the ask
			local entryT = ReceiveContact.entryTime(traj, t, root, 1, P.Horizon, P.ScanStep)
			local f = ReceiveContact.frame(st, traj, t, dt, root, R, P, entryT)
			ask = nil
			if f then
				local pose, info =
					ReceiveContact.body(STANCE, f.b, f.zones, f.bw, LEGS, base, P, prev, dt, f.gate)
				prev = if info
					then { shift = info.shift, want = info.want, pose = info.pose, w = info.w }
					else nil
				if ReceiveContact.asksNudge(f.w, t, f.tc, dt, P) then
					local lr = ReceiveContact.leanReach(P)
					local need = math.clamp(Vector3.new(f.b.spine.X, 0, f.b.spine.Z).Magnitude / lr, 0, 1)
					local leaned = ArmReach.lean("Receive", root, pose, f.target, RIG, P.MaxLean * need, f.w)
					local torso = ArmReach.torsoFrame(root, leaned, RIG)
					local solved =
						ArmReach.solvePlatform(torso, leaned, f.target, RIG, SOFT, P.Proximal, P.Passes)
					local posed = leaned
					for _, s in ArmReach.Arms.Receive do
						local q = solved[s]
						posed = ArmReach.apply(posed, s, q[1], q[2], q[3], q[4], f.w)
					end
					local real = f.target + (f.real - f.pc)
					ask = {
						key = traj,
						gap = ArmReach.platformPoint(torso, posed, RIG, P.Proximal) - real,
						tc = f.tc,
					}
				end
			end
		end
		local at = touchAt
		if at == nil then
			return out
		end
		-- the touch swapped the path; the same frame's redraw, then the outgoing frames (the body asks nothing: reachHit)
		local outPath = Trajectory.new(
			Trajectory.positionAt(traj, at),
			ReceiveContact.passDir(root, P) * 10 + Vector3.new(0, 25, 0),
			at,
			nil,
			G,
			0
		)
		ReceiveContact.nudgeSource(n, nil, nil, nil)
		local last = ReceiveContact.nudgeStep(n, outPath, at, 0, at, true, outPath.v0, 10, RECONCILE, P)
		out.after = last
		local sideSeen = false
		for k = 1, math.ceil(0.4 * fps) do
			local t = at + k * dt
			local vel = Trajectory.velocityAt(outPath, t)
			local d = ReceiveContact.nudgeStep(n, outPath, t, dt, t, true, vel, 10, RECONCILE, P)
			out.peak = math.max(out.peak, d.Magnitude)
			out.grew = math.max(out.grew, d.Magnitude - last.Magnitude)
			last = d
			local since = t - at
			if not sideSeen and since >= P.SideTime - 1e-9 then
				sideSeen = true
				local u = outPath.v0.Unit
				out.sideAt = (d - u * d:Dot(u)).Magnitude
			end
			if since >= RECONCILE - 1e-9 then
				out.lateMax = math.max(out.lateMax, d.Magnitude)
			end
		end
		return out
	end

	local function row33(uncoveredOf: (gap: Vector3) -> number, tag: string)
		do
			local lines = {}
			local bad = {}
			for _, fps in FPS do
				for _, ball in STUDIO_BALLS do
					local name, side, y = ball[1] :: string, ball[2] :: number, ball[3] :: number
					local d = driveNudge(side, y, fps)
					local function check(ok: boolean, msg: string)
						if not ok then
							table.insert(bad, `{name} @ {fps}: {msg}`)
						end
					end
					check(d.touched, "never touched the box")
					check(d.gap.Magnitude > 1e-3, "the body asked nothing on the touch frame")
					check(d.early <= 1e-6, `drawn off the path before the ease-in ({d.early})`)
					check(d.peak <= P.CheatMax + 1e-6, `above CheatMax ({d.peak})`)
					-- the touch frame: what CheatMax covers of the gap is closed (the rest is the budget's miss)
					local left = (d.gap - d.before).Magnitude
					local uncovered = uncoveredOf(d.gap)
					check(left <= uncovered + 0.1, `the touch frame leaves {left} of {d.gap.Magnitude}`)
					check(
						(d.after - d.before).Magnitude <= 1e-6,
						"the path swap dropped the nudge in its own frame"
					)
					check(d.grew <= 1e-6, `the nudge grew after the touch ({d.grew})`)
					check(d.sideAt <= 1e-6, `sideways part {d.sideAt} at SideTime`)
					check(d.lateMax == 0, `not back on the path at ReconcileTime ({d.lateMax})`)
					if fps == 60 then
						table.insert(
							lines,
							string.format(
								"| %s | %.2f | %.2f | %.2f |",
								name,
								d.gap.Magnitude,
								d.before.Magnitude,
								left
							)
						)
					end
				end
			end
			print(
				`[ReceiveContact] row 33{tag} @ 60 (ball | the body's gap at the contact | nudge drawn on the touch frame | left):\n`
					.. table.concat(lines, "\n")
			)
			expect.truthy(#bad == 0, `{#bad} failed: ` .. table.concat(bad, "; "))
		end
	end
	test(
		"row 33 (T-202 item 7): the drawn ball's nudge around an armed receive, in the renderer's frame order",
		function()
			row33(function(gap: Vector3): number
				return math.max(gap.Magnitude - P.CheatMax, 0)
			end, "")
		end
	)
	-- T-244 batch report, the live twin. On the thin slab the body's gap at the contact was small, so CheatMax covered
	-- it along its own direction (uncovered = |gap| - CheatMax). On today's box the gaps are 0.74-2.49 and mostly
	-- vertical, so the cheat's own rule, the vertical part first (ReceiveContact.cheat's capVertFirst), decides what it
	-- covers. The twin's bar: the touch frame leaves at most the part a vertical-first cap of CheatMax can't cover (+ 0.1),
	-- computed here, not with the module's helper. Every other check is the row's.
	-- Mutant (by hand, Dec 8): nudgeStep drawing half the cheat (`cheat(...) * 0.5`) fails it.
	local function uncoveredVertFirst(gap: Vector3): number
		local cap = P.CheatMax
		if gap.Magnitude <= cap then
			return 0
		end
		local vy = math.clamp(gap.Y, -cap, cap)
		local hz = Vector3.new(gap.X, 0, gap.Z)
		local room = math.sqrt(math.max(cap * cap - vy * vy, 0))
		local hs = if hz.Magnitude > 1e-9 then hz.Unit * math.min(hz.Magnitude, room) else Vector3.zero
		return (gap - Vector3.new(hs.X, vy, hs.Z)).Magnitude
	end
	test(
		"row 33 (T-202 item 7): the drawn ball's nudge around an armed receive, in the renderer's frame order (live box)",
		function()
			row33(uncoveredVertFirst, " (live box)")
		end
	)

	test(
		"row 34 (T-202 item 7): the nudge's exits: a near bounce, a pass-by, a stale ask, a landed ball",
		function()
			local along = Vector3.new(12, 6, 0)
			local gap = Vector3.new(0.2, 0.25, 0.1)
			local keyA, keyB = { "a" }, { "b" }
			for _, fps in FPS do
				local dt = 1 / fps
				local tc = T0 + 0.5
				-- the first frame at or after tc (never exactly on it)
				local i0 = math.ceil((tc - T0) * fps + 1e-6)
				local function runTo(n: ReceiveContact.Nudge, key: any): Vector3
					local d = Vector3.zero
					for i = i0 - 6, i0 do
						local t = T0 + i * dt
						d = ReceiveContact.nudgeStep(n, key, t, dt, t, true, along, 10, RECONCILE, P)
					end
					return d
				end
				-- (a) the touch 0.03 s before the new path's bounce: zero from there on, never growing
				local n = ReceiveContact.newNudge()
				ReceiveContact.nudgeSource(n, keyA, gap, tc)
				local full = runTo(n, keyA)
				expect.vecNear(full, gap, 1e-6, `{fps}: the gap is closed on the first frame at or after tc`)
				local at = T0 + i0 * dt
				local d0 = ReceiveContact.nudgeStep(n, keyB, at, 0, at, true, along, 0.03, RECONCILE, P)
				expect.vecNear(d0, gap, 1e-6, `{fps}: intact on the touch frame`)
				local last = d0.Magnitude
				for k = 1, math.ceil(0.2 * fps) do
					local t = at + k * dt
					local d =
						ReceiveContact.nudgeStep(n, keyB, t, dt, t, true, along, 0.03 - k * dt, RECONCILE, P)
					expect.truthy(d.Magnitude <= last + 1e-9, `{fps}: never grows before a bounce`)
					last = d.Magnitude
					if k * dt >= 0.03 - 1e-9 then
						expect.truthy(
							d.Magnitude == 0,
							`{fps}: on the path at the bounce (+{k} frames: {d.Magnitude})`
						)
					end
				end
				-- (b) a pass-by: no touch, the same path: held to tc + one frame, then released; zero within ReconcileTime
				n = ReceiveContact.newNudge()
				ReceiveContact.nudgeSource(n, keyA, gap, tc)
				runTo(n, keyA)
				local releasedAt: number? = nil
				for k = 1, math.ceil(0.3 * fps) do
					local t = at + k * dt
					local d = ReceiveContact.nudgeStep(n, keyA, t, dt, t, true, along, 10, RECONCILE, P)
					if t <= tc + dt then
						expect.vecNear(d, gap, 1e-6, `{fps}: held to tc + one frame`)
					else
						releasedAt = releasedAt or t
						if t - (releasedAt :: number) >= RECONCILE - 1e-9 then
							expect.truthy(d.Magnitude == 0, `{fps}: a passed ball is back on its path`)
						end
					end
				end
				expect.truthy(releasedAt ~= nil, `{fps}: a pass-by is released`)
				-- (c) an ask for another path draws nothing, ever
				n = ReceiveContact.newNudge()
				ReceiveContact.nudgeSource(n, keyA, gap, tc)
				expect.truthy(runTo(n, keyB).Magnitude == 0, `{fps}: a stale ask draws nothing`)
				-- (d) a landed ball draws nothing and drops a running release
				n = ReceiveContact.newNudge()
				ReceiveContact.nudgeSource(n, keyA, gap, tc)
				runTo(n, keyA)
				local landed =
					ReceiveContact.nudgeStep(n, keyA, at + dt, dt, at + dt, false, along, 0, RECONCILE, P)
				expect.truthy(landed.Magnitude == 0, `{fps}: a landed ball draws nothing`)
				expect.truthy(n.rel == nil, `{fps}: no release left on a landed ball`)
				-- (e) a gap past CheatMax is capped through the whole run
				n = ReceiveContact.newNudge()
				ReceiveContact.nudgeSource(n, keyA, Vector3.new(1.5, 0.4, 0.8), tc)
				expect.truthy(runTo(n, keyA).Magnitude <= P.CheatMax + 1e-6, `{fps}: capped`)
			end
			-- a cleared / bad ask
			local n = ReceiveContact.newNudge()
			ReceiveContact.nudgeSource(n, keyA, gap, T0)
			expect.truthy(n.key == keyA, "an ask is kept")
			ReceiveContact.nudgeSource(n, keyA, gap, 0 / 0)
			expect.truthy(n.key == nil, "a NaN contact time clears it")
			ReceiveContact.nudgeSource(n, keyA, Vector3.new(0 / 0, 0, 0), T0)
			expect.truthy(n.key == nil, "a NaN gap clears it")
			ReceiveContact.nudgeSource(n, keyA, gap, T0)
			ReceiveContact.nudgeSource(n, nil, nil, nil)
			expect.truthy(n.key == nil, "nil clears it")
			-- settle: decay's own law over the first half of the limit, zero from the limit on
			local off = Vector3.new(0.1, 0.3, 0.2)
			expect.vecNear(
				ReceiveContact.settle(off, along, RECONCILE / 4, RECONCILE, P),
				ReceiveContact.decay(off, along, RECONCILE / 4, P),
				1e-9,
				"settle = decay in the first half"
			)
			expect.truthy(
				ReceiveContact.settle(off, along, RECONCILE, RECONCILE, P).Magnitude == 0,
				"zero at the limit"
			)
			expect.truthy(ReceiveContact.settle(off, along, 0, 0, P).Magnitude == 0, "no time left: zero")
			-- no snap at the limit: the fade has taken it to (almost) nothing just before
			local nearEnd = ReceiveContact.settle(off, along, RECONCILE * 0.99, RECONCILE, P)
			expect.truthy(
				nearEnd.Magnitude <= 0.02 * off.Magnitude,
				`fades out before the limit ({nearEnd.Magnitude})`
			)
			local mid = ReceiveContact.settle(off, along, RECONCILE * 0.75, RECONCILE, P)
			expect.vecNear(
				mid,
				ReceiveContact.decay(off, along, RECONCILE * 0.75, P) * 0.5,
				1e-9,
				"half faded at 3/4"
			)
			-- asksNudge: a reaching body near its contact only
			local dt = 1 / 60
			local tc = T0 + 1
			expect.truthy(ReceiveContact.asksNudge(1, tc - P.CheatLead, tc, dt, P), "at the ease-in")
			expect.truthy(ReceiveContact.asksNudge(P.NudgeWeight, tc, tc, dt, P), "at the weight's edge")
			expect.truthy(not ReceiveContact.asksNudge(P.NudgeWeight - 0.01, tc, tc, dt, P), "not reaching")
			expect.truthy(not ReceiveContact.asksNudge(1, tc - P.CheatLead - 2 * dt, tc, dt, P), "too early")
			expect.truthy(not ReceiveContact.asksNudge(1, tc + 2 * dt, tc, dt, P), "past the contact")
			-- firstAsk: the earliest contact
			local a1 = { key = keyA, gap = gap, tc = 5 }
			local a2 = { key = keyA, gap = gap, tc = 4 }
			expect.truthy(ReceiveContact.firstAsk(nil, nil) == nil, "nobody asks")
			expect.truthy(
				ReceiveContact.firstAsk(a1, nil) == a1 and ReceiveContact.firstAsk(nil, a1) == a1,
				"one asks"
			)
			expect.truthy(
				ReceiveContact.firstAsk(a1, a2) == a2 and ReceiveContact.firstAsk(a2, a1) == a2,
				"the earliest"
			)
		end
	)

	test("row 35 (T-202 item 7): the wiring: the nudge is on the ball part only", function()
		local br = fs.readFile("src/client/Controllers/BallRenderer.luau")
		local ba = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local function has(src: string, needle: string)
			expect.truthy(string.find(src, needle, 1, true) ~= nil, `has {needle}`)
		end
		-- nothing reads the part's position back: the path's position is the one every test and offset uses
		expect.truthy(
			string.find(br, "ball.Position", 1, true) == nil,
			"BallRenderer never reads ball.Position"
		)
		has(br, "pathPos = pos\n\tlocal shown = pos + contactNudge(track, clock, stepDt, flying)")
		has(br, "ball.CFrame = CFrame.new(shown) * rotation")
		has(br, "previousPos = if inFlight and ball.Parent ~= nil then pathPos else nil")
		has(br, "return pathPos -- T-202 item 7")
		has(br, "Reconcile.offsetFrom(pathPos, (drawAt(track, drawClock(now))))")
		has(br, "freezeHold = FreezePredict.hold(pathPos)")
		has(br, "pathPos = pos\n\tlocal shown = pos + contactNudge(track, now, 0, true)") -- RedrawNow
		has(br, "nudge = ReceiveContact.newNudge() -- T-202 item 7: no ball, no nudge")
		local _, sets = string.gsub(br, "pathPos = ", "")
		expect.equal(sets, 3, "pathPos is set at its declaration, in render and in RedrawNow only")
		-- one ask a frame, the earliest contact; a touch ends the body's ask; replays ask nothing (no SetContactNudge)
		has(ba, "ask = ReceiveContact.firstAsk(ask, states[character].rcNudge)")
		has(ba, "BallRenderer:SetContactNudge(ask)")
		has(ba, "st.rcNudge = nil -- T-202 item 7: the touch came")
		has(ba, "ReceiveContact.asksNudge(w, path.t, tc, dt, rcP)")
		has(ba, "stepCharacter(rig.st, false, f.gameT, dt, ball, ballVel, path)")
		local rf = string.find(ba, "local function replayFrame", 1, true) :: number
		local rb = string.find(ba, "function BodyAnimator:ReplayBegin", 1, true) :: number
		expect.truthy(
			string.find(string.sub(ba, rf, rb), "SetContactNudge", 1, true) == nil,
			"a replay never asks the live ball"
		)
	end)

	-- T-202 part 2c item 12 (8:10 PM PST Dec 5, from T-207): a bot's touch lands at its box entry, so its layer aims there
	-- as our own armed press does; a remote human's click can't be predicted (no entry).
	test(
		"row 36 (T-202 part 2c item 12): a bot's contact is its box entry; a remote human's frames are today's",
		function()
			local bad = {}
			local lines = {}
			local better = 0
			for _, fps in FPS do
				local dt = 1 / fps
				for _, ball in STUDIO_BALLS do
					local name, side, y = ball[1] :: string, ball[2] :: number, ball[3] :: number
					local bot = driveTouch(side, y, fps, false, "bot")
					local own = driveTouch(side, y, fps, true)
					local off = driveTouch(side, y, fps, false)
					local remote = driveTouch(side, y, fps, false, "remote")
					if bot.touchT == math.huge then
						table.insert(bad, `{name} @ {fps}: never touched the box`)
						continue
					end
					-- the bot's contact = the entry (the last frame before the touch predicted it within a frame)
					if bot.tcErr > dt + 1e-6 then
						table.insert(bad, `{name} @ {fps}: bot tc {bot.tcErr} s off the touch`)
					end
					-- a bot over the whole Horizon = our own armed press over the whole Horizon, frame for frame
					if bot.gap ~= own.gap or bot.tcErr ~= own.tcErr then
						table.insert(
							bad,
							`{name} @ {fps}: bot {bot.gap} / {bot.tcErr} vs own {own.gap} / {own.tcErr}`
						)
					end
					-- the remote human: no entry, so today's closest approach exactly
					if remote.gap ~= off.gap or remote.tcErr ~= off.tcErr or remote.touchT ~= off.touchT then
						table.insert(
							bad,
							`{name} @ {fps}: remote {remote.gap} / {remote.tcErr} vs today {off.gap} / {off.tcErr}`
						)
					end
					if math.abs(side) <= 2.5 then
						if bot.gap > off.gap + 0.02 then
							table.insert(
								bad,
								`{name} @ {fps}: the bot's entry widens the gap ({off.gap} -> {bot.gap})`
							)
						end
						if bot.gap < off.gap - 0.1 then
							better += 1
						end
					end
					if fps == 60 then
						table.insert(
							lines,
							string.format(
								"| %s | %.2f | %.2f | %.3f | %.3f |",
								name,
								off.gap,
								bot.gap,
								off.tcErr,
								bot.tcErr
							)
						)
					end
				end
			end
			print(
				"[ReceiveContact] row 36 @ 60 (ball | touch-frame gap remote / today -> bot | tc err today -> bot s):\n"
					.. table.concat(lines, "\n")
			)
			expect.truthy(#bad == 0, `{#bad} failed: ` .. table.concat(bad, "; "))
			expect.truthy(
				better >= 24,
				`the bot's entry closes the gap ({better} of 27 ball-fps pairs by >= 0.1)`
			)
			-- the windows
			expect.equal(ReceiveContact.entryWindow("bot", nil, P.Horizon), P.Horizon, "bot: the Horizon")
			expect.equal(
				ReceiveContact.entryWindow("bot", 0.01, P.Horizon),
				P.Horizon,
				"bot: no arm to run out"
			)
			expect.equal(
				ReceiveContact.entryWindow("remote", 0.3, P.Horizon),
				nil,
				"remote: none, armed or not"
			)
			expect.equal(ReceiveContact.entryWindow("remote", nil, P.Horizon), nil, "remote: none")
			expect.equal(ReceiveContact.entryWindow("own", nil, P.Horizon), nil, "own unarmed: none")
			expect.equal(ReceiveContact.entryWindow("own", 0.2, 1), 0.2, "own: the arm's time left")
			expect.equal(ReceiveContact.entryWindow("own", 5, 1), 1, "own: capped at the Horizon")
			expect.equal(ReceiveContact.entryWindow("own", 0 / 0, 1), nil, "own NaN left")
			expect.equal(ReceiveContact.entryWindow("own", -0.1, 1), nil, "own expired")
			expect.equal(ReceiveContact.entryWindow("bot", nil, 0 / 0), nil, "NaN horizon")
		end
	)

	test(
		"row 37 (T-202 part 2c item 12): the kept contact: a ball already in the box stays the contact",
		function()
			-- slow flat balls (the root faces +X): they meet the box's front skin well before their closest approach to the
			-- sweet spot, so a frame two frames inside the box has a later closest approach to re-aim at
			local sweet = ReceiveContact.sweetSpot(ROOT, P)
			local n = 0
			for _, sideZ in { -1.5, 0, 1.5 } do
				for _, v in { Vector3.new(-8, 0, 0), Vector3.new(-12, -2, 0.5) } do
					local traj = pathThrough(sweet + Vector3.new(0, 0, sideZ), v)
					local closeT = 0
					for _, fps in FPS do
						local dt = 1 / fps
						local entry = ReceiveContact.entryTime(traj, T0, ROOT, 1, 2, P.ScanStep)
						expect.truthy(entry ~= nil, `{sideZ} / {v} @ {fps}: an entry`)
						local e = entry :: number
						closeT = (ReceiveContact.predict(traj, e, sweet, P) :: any).tc :: number
						expect.truthy(
							closeT > e + 4 * dt,
							`{sideZ} / {v} @ {fps}: the closest approach comes later`
						)
						-- drive the same state frame by frame from 0.5 s before the entry to two frames inside the box
						local bot: ReceiveContact.FrameState, remote: ReceiveContact.FrameState = {}, {}
						local first = math.floor((e - 0.5 - T0) / dt)
						local inside = 0
						for i = first, math.ceil((e - T0) / dt) + 2 do
							local now = T0 + i * dt
							if now < T0 then
								continue
							end
							local window = ReceiveContact.entryWindow("bot", nil, P.Horizon) :: number
							local entryT = ReceiveContact.entryTime(traj, now, ROOT, 1, window, P.ScanStep)
							local f = ReceiveContact.frame(bot, traj, now, dt, ROOT, R, P, entryT)
							local g = ReceiveContact.frame(remote, traj, now, dt, ROOT, R, P, nil)
							if now >= e then
								inside += 1
								expect.equal(
									entryT,
									now,
									`{sideZ} / {v} @ {fps}: inside the box the entry is now`
								)
								expect.truthy(f ~= nil, `{sideZ} / {v} @ {fps}: the bot keeps a contact`)
								local tc = (f :: any).tc :: number
								expect.truthy(
									tc >= e - dt - 1e-9 and tc <= e + 1e-9,
									`{sideZ} / {v} @ {fps}: tc {tc - e} s from the entry (kept, not re-aimed)`
								)
								-- a remote human (no entry) still aims at the later closest approach on the same frame
								expect.truthy(
									g ~= nil and math.abs((g :: any).tc - closeT) < 0.01,
									`{sideZ} / {v} @ {fps}: today aims at the closest approach`
								)
							end
						end
						expect.truthy(inside >= 2, `{sideZ} / {v} @ {fps}: {inside} frames inside the box`)
						n += 1
					end
				end
			end
			expect.equal(n, 18, "3 sides x 2 balls x 3 frame rates")
		end
	)

	test(
		"row 38 (T-202 part 2c item 12): a dive ball: entryTime's Dive kind is the dive box's entry",
		function()
			local function truth(traj: Trajectory.Trajectory, from: number, window: number): number?
				local step = 1e-4
				local prev = Trajectory.positionAt(traj, from)
				if TouchMath.diveSweepFraction(prev, prev, ROOT, 1, 0) then
					return from
				end
				for i = 1, math.ceil(window / step) do
					local t = from + i * step
					local pos = Trajectory.positionAt(traj, t)
					local fr = TouchMath.diveSweepFraction(prev, pos, ROOT, 1, 0)
					if fr then
						return t - step + fr * step
					end
					prev = pos
				end
				return nil
			end
			local n, differs = 0, 0
			for _, ball in STUDIO_BALLS do
				local side, y = ball[2] :: number, ball[3] :: number
				local p0 = ROOT * Vector3.new(side / 2, 5, -18)
				local target = ROOT * Vector3.new(side, y, -1.4)
				local traj = Trajectory.new(p0, (target - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
				for _, fps in FPS do
					local now = T0 + 0.5 + 1 / fps
					local want = truth(traj, now, P.Horizon)
					local got = ReceiveContact.entryTime(traj, now, ROOT, 1, P.Horizon, P.ScanStep, "Dive")
					if want == nil then
						expect.equal(got, nil, `{ball[1]} @ {fps}: no dive entry`)
						continue
					end
					expect.truthy(got ~= nil, `{ball[1]} @ {fps}: a dive entry`)
					expect.near(got :: number, want, 2e-3, `{ball[1]} @ {fps}: the dive box's entry (2 ms)`)
					local rcv = ReceiveContact.entryTime(traj, now, ROOT, 1, P.Horizon, P.ScanStep)
					if rcv == nil or math.abs(rcv - (got :: number)) > 5e-3 then
						differs += 1
					end
					n += 1
				end
			end
			expect.truthy(n >= 15, `{n} ball-fps pairs reach the dive box`)
			expect.truthy(
				differs >= 3,
				`the dive box is not the receive box ({differs} pairs differ by > 5 ms)`
			)
			-- the default is the receive box (no change to the own-press call)
			local traj = pathThrough(ReceiveContact.sweetSpot(ROOT, P), Vector3.new(-30, -5, 0))
			expect.equal(
				ReceiveContact.entryTime(traj, T0, ROOT, 1, 1, P.ScanStep),
				ReceiveContact.entryTime(traj, T0, ROOT, 1, 1, P.ScanStep, "Receive")
			)
		end
	)

	test(
		"row 39 (T-202 part 2c item 12): the wiring: bots get their entry, remote humans none, the pre-start own only",
		function()
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local function has(needle: string)
				expect.truthy(string.find(src, needle, 1, true) ~= nil, `BodyAnimator has {needle}`)
			end
			has("states[character].bot = if isBot[character] then botHitboxMult(character) else nil")
			has("\telseif st.bot then\n")
			has('armed = { who = "bot", mult = st.bot }')
			has('local zoned = type(z) == "number" and Zone.activeAt(z, GameClock.now())')
			has("return if zoned then Config.Zone.HitboxMultiplier else 1")
			has("ReceiveContact.entryWindow(armed.who, armed.left, rcP.Horizon)")
			has('if entryT and armed and armed.who == "own" and not (shot and shot.name == "Receive") then')
			-- a remote human (neither local nor a bot) gets no ArmedEntry: the only two builders are own and bot
			local _, builders = string.gsub(src, "	armed = ", "")
			expect.equal(builders, 2, "armed is built for the local player and bots only")
		end
	)
	-- T-202 part 2c item 10: dive contacts
	local DIVE = PoseMath.expand(Config.Anim.Poses.DiveContact)
	local DTORSO = ArmReach.torsoFrame(ROOT, DIVE, ArmReach.T062)
	local function diveTruth(traj: Trajectory.Trajectory, from: number, window: number): number?
		local step = 1e-4
		local prev = Trajectory.positionAt(traj, from)
		if TouchMath.diveSweepFraction(prev, prev, ROOT, 1, 0) then
			return from
		end
		for i = 1, math.ceil(window / step) do
			local t = from + i * step
			local pos = Trajectory.positionAt(traj, t)
			local fr = TouchMath.diveSweepFraction(prev, pos, ROOT, 1, 0)
			if fr then
				return t - step + fr * step
			end
			prev = pos
		end
		return nil
	end
	-- balls dropping into the dive box (centre ROOT + facing x BoxForward - up x BoxDown) from across the net
	local boxCF = TouchMath.diveBox(ROOT, 1)
	local DIVE_BALLS: { { any } } = {}
	for _, z in { -1.2, 0, 1.2 } do
		for _, v in { Vector3.new(-15, -20, 0), Vector3.new(-30, -12, 2), Vector3.new(-6, -28, -1) } do
			table.insert(DIVE_BALLS, { boxCF.Position + Vector3.new(0, 0.3, z), v })
		end
	end

	test(
		"row 40 (T-202 part 2c item 10): one arm: the dive's reaching forearm lands, not the midpoint or the hand",
		function()
			expect.equal(ReceiveContact.diveSide(false), "Right")
			expect.equal(ReceiveContact.diveSide(true), "Left")
			local rig = ArmReach.T062
			for _, side in { "Left", "Right" } do
				local e, w = ArmReach.jointPos(side, DTORSO, DIVE, rig)
				local want = w + (e - w).Unit * P.Proximal
				expect.vecNear(
					ArmReach.platformPoint(DTORSO, DIVE, rig, P.Proximal, { side }),
					want,
					1e-6,
					side
				)
			end
			expect.truthy(
				(ArmReach.platformPoint(DTORSO, DIVE, rig, P.Proximal, { "Right" }) - ArmReach.platformPoint(
					DTORSO,
					DIVE,
					rig,
					P.Proximal
				)).Magnitude > 0.3,
				"one arm is not the two arms' midpoint"
			)
			local home = ArmReach.platformPoint(DTORSO, DIVE, rig, P.Proximal, { "Right" })
			local n, covered, handOff = 0, 0, 0
			for i = -3, 3 do
				for j = -3, 3 do
					for k = -2, 2 do
						local target = home + Vector3.new(i * 0.3, j * 0.3, k * 0.3)
						n += 1
						local _, best = ArmReach.solvePlatform(
							DTORSO,
							DIVE,
							target,
							rig,
							SOFT,
							P.Proximal,
							6,
							nil,
							{ "Right" }
						)
						if best <= 0.05 then
							covered += 1
							local solved = ArmReach.solvePlatform(
								DTORSO,
								DIVE,
								target,
								rig,
								SOFT,
								P.Proximal,
								P.Passes,
								nil,
								{ "Right" }
							)
							expect.equal(solved.Left, nil, "the other arm is not solved")
							local a = solved.Right
							local pose = ArmReach.apply(DIVE, "Right", a[1], a[2], a[3], a[4], 1)
							local fp = ArmReach.platformPoint(DTORSO, pose, rig, P.Proximal, { "Right" })
							expect.truthy(
								(fp - target).Magnitude <= 0.15,
								`forearm {(fp - target).Magnitude} from {target}`
							)
							handOff += (ArmReach.handPos("Right", DTORSO, pose, rig) - target).Magnitude
						end
					end
				end
			end
			print(
				`[ReceiveContact] row 40: the dive's right forearm reaches {covered} of {n} points round its own`
			)
			expect.truthy(covered >= 60, `a real patch ({covered})`)
			expect.truthy(handOff / covered >= 0.2, `the hand sits off the target (mean {handOff / covered})`)
		end
	)

	test(
		"row 41 (T-202 part 2c item 10): diveFrame: the dive box's entry, latched at the touch, released, done",
		function()
			local n = 0
			for bi, ball in DIVE_BALLS do
				local traj = pathThrough(ball[1], ball[2])
				for _, fps in FPS do
					local dt = 1 / fps
					local state: ReceiveContact.DiveState = {}
					local key = {}
					local entry = diveTruth(traj, T0, 1.2) :: number
					expect.truthy(entry ~= nil, `ball {bi}: enters the dive box`)
					local t = T0 + 0.3
					local cur = traj
					local touched: number? = nil
					local latchedTarget: Vector3? = nil
					local sawFull, doneAt = false, nil :: number?
					for _ = 1, math.ceil(1.5 * fps) do
						t += dt
						if touched == nil and t >= entry then
							touched = t
							-- the touch: the ball leaves on the dive's pop (starts inside the box)
							cur = TouchMath.buildDive(traj, entry, TouchMath.blockerSide(ROOT))
						end
						local f = ReceiveContact.diveFrame(state, key, cur, t, dt, ROOT, 1, R, P)
						if touched == nil then
							if t >= entry - P.Horizon + dt then
								expect.truthy(f ~= nil, `ball {bi} @ {fps}: an entry ahead`)
							end
							if f then
								local want = diveTruth(traj, t, P.Horizon)
								expect.near(
									f.tc,
									want :: number,
									2e-3,
									`ball {bi} @ {fps}: tc = the dive box's entry`
								)
								local c = Trajectory.positionAt(traj, f.tc)
								expect.near(
									(c - f.target).Magnitude,
									R,
									1e-6,
									"the target on the ball's surface"
								)
								expect.vecNear(f.target, c - f.n * R, 1e-6, "along -n")
								local g, k = BallSim.feelFor("Dive")
								local vOut = TouchMath.diveVelocity(c, TouchMath.blockerSide(ROOT), g, k)
								expect.truthy(f.n:Dot(vOut.Unit) > 0.3, `ball {bi}: n leans toward the pop`)
								latchedTarget = f.target
							end
						elseif f then
							expect.truthy(f.latched, `ball {bi} @ {fps}: latched after the touch`)
							expect.near(f.tc, entry, 2e-3, "tc stays the entry")
							expect.vecNear(f.target, latchedTarget :: Vector3, 0.05, "the target stays")
							if t - (touched :: number) < dt * 0.5 then
								expect.near(f.w, 1, 1e-6, "full on the touch frame")
							end
							sawFull = sawFull or f.w >= 1 - 1e-6
						else
							doneAt = doneAt or t
						end
						if doneAt then
							expect.equal(f, nil, `ball {bi} @ {fps}: done for this dive`)
						end
					end
					expect.truthy(sawFull, `ball {bi} @ {fps}: full weight at the touch`)
					expect.truthy(
						doneAt ~= nil and (doneAt :: number) <= entry + 2 * dt + P.IkRelease + 1e-6,
						`ball {bi} @ {fps}: released by tc + frame + IkRelease`
					)
					-- a new dive (key) predicts again on a fresh ball
					local again = ReceiveContact.diveFrame(state, {}, traj, T0 + 0.3, dt, ROOT, 1, R, P)
					local want = diveTruth(traj, T0 + 0.3, P.Horizon)
					expect.equal(again ~= nil, want ~= nil, "a new key predicts again")
					n += 1
				end
			end
			expect.equal(n, #DIVE_BALLS * 3)
			-- a ball passing well wide of the box: nil
			local wide = pathThrough(boxCF.Position + Vector3.new(0, 0, 8), Vector3.new(-15, -20, 0))
			expect.equal(
				ReceiveContact.diveFrame({}, {}, wide, T0 + 0.4, 1 / 60, ROOT, 1, R, P),
				nil,
				"no entry: nil"
			)
		end
	)

	test(
		"row 42 (T-202 part 2c item 10): frame-driven at 30 / 60 / 144: the reaching forearm on the ball at the touch",
		function()
			local rig = ArmReach.T062
			local landed, total = 0, 0
			for _, mirror in { false, true } do
				local side = ReceiveContact.diveSide(mirror)
				local other = if side == "Right" then "Left" else "Right"
				local pose0 = if mirror then PoseMath.mirror(DIVE) else DIVE
				local torso = ArmReach.torsoFrame(ROOT, pose0, rig)
				for bi, ball in DIVE_BALLS do
					local traj = pathThrough(ball[1], ball[2])
					local entry = diveTruth(traj, T0, 1.2) :: number
					for _, fps in FPS do
						local dt = 1 / fps
						local state: ReceiveContact.DiveState = {}
						local prev: { number }? = nil
						local t = T0 + 0.3
						local key = {}
						local touchedChecked = false
						for _ = 1, math.ceil(1.0 * fps) do
							t += dt
							local f = ReceiveContact.diveFrame(state, key, traj, t, dt, ROOT, 1, R, P)
							if f == nil or not (f.w > 1e-3) then
								prev = nil
								continue
							end
							local solved = ArmReach.solvePlatform(
								torso,
								pose0,
								f.target,
								rig,
								SOFT,
								P.Proximal,
								P.Passes,
								if prev then { [side] = prev } else nil,
								{ side }
							)
							local cap = ReceiveContact.stepLimit(dt, t, f.tc, P)
							local a = ReceiveContact.limitAngles(prev, solved[side], cap)
							if prev then
								for i = 1, 4 do
									expect.truthy(
										math.abs(a[i] - prev[i]) <= ReceiveContact.frameBar(dt, P) + 1e-6,
										`angle {i} moved {math.abs(a[i] - prev[i])}`
									)
								end
							end
							prev = a
							local pose = ArmReach.apply(pose0, side, a[1], a[2], a[3], a[4], f.w)
							expect.equal(
								pose[other .. "Shoulder"],
								pose0[other .. "Shoulder"],
								"the other arm stays"
							)
							if not touchedChecked and t >= entry then
								touchedChecked = true
								total += 1
								local _, best = ArmReach.solvePlatform(
									torso,
									pose0,
									f.target,
									rig,
									SOFT,
									P.Proximal,
									6,
									nil,
									{ side }
								)
								local fp = ArmReach.platformPoint(torso, pose, rig, P.Proximal, { side })
								local gap = (fp - f.target).Magnitude
								if best <= 0.05 then
									expect.truthy(
										gap <= 0.15,
										`{side} ball {bi} @ {fps}: forearm {gap} from the target`
									)
									landed += 1
								end
							end
						end
					end
				end
			end
			print(
				`[ReceiveContact] row 42: the reaching forearm meets {landed} of {total} dive touches (the rest out of the arm's reach)`
			)
			expect.truthy(total == #DIVE_BALLS * 3 * 2, `every ball touched ({total})`)
			expect.truthy(landed >= 6, `the arm reaches a real share ({landed})`)
		end
	)

	test("row 43 (T-202 part 2c item 10): the wiring: the Dive hold's forearm reach", function()
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local function has(needle: string)
			expect.truthy(string.find(src, needle, 1, true) ~= nil, `BodyAnimator has {needle}`)
		end
		has("local diveMult = if isLocal then ownMult else st.bot or 1")
		has("pose = diveReach(st, pose, now, dt, path, diveMult)")
		has("local side = ReceiveContact.diveSide(shot.mirror == true)")
		has("ReceiveContact.diveFrame(\n\t\t\tst.diveRc,\n\t\t\tshot,")
		has(
			"a = ReceiveContact.limitAngles(prev, solved[side], ReceiveContact.stepLimit(dt, path.t, out.tc, rcP))"
		)
		has("if skip and prev then\n\t\ta = prev")
		has('\t"diveRc", -- T-202 part 2c item 10')
		has('\t"diveSolve",\n')
		local a = string.find(src, "pose = armReach(st, pose, holdBase", 1, true)
		local b = string.find(src, "pose = diveReach(st, pose", 1, true)
		expect.truthy(a ~= nil and b ~= nil and (a :: number) < (b :: number), "diveReach after armReach")
	end)
	-- T-202 part 2c, the replay path: replay rigs run the layer on the recorded path at the frame's gameT.
	test(
		"row 44 (T-202 part 2c replay path): a replay's layer = the live layer on the recorded path",
		function()
			local fps = 60
			local dt = 1 / fps
			local sweet = ReceiveContact.sweetSpot(ROOT, P)
			for _, ball in BALLS do
				-- through the sweet spot `lead` s after T0, starting on our side of the net (no break before the touch)
				local lead = math.min(0.35, 15 / math.abs(ball.v.X))
				local at = sweet + Vector3.new(0, 0.6, 0.5)
				local v0 = ball.v + Vector3.new(0, G * lead, 0)
				local traj = Trajectory.new(
					at - v0 * lead + Vector3.new(0, 0.5 * G * lead * lead, 0),
					v0,
					T0,
					nil,
					G,
					0
				)
				local land = BallSim.plan(traj)
				local brk = land.netTime or land.tapeTime or land.faultTime
				local stopT = math.min(land.landTime, brk or math.huge)
				expect.truthy(
					stopT > T0 + lead + 2 / fps,
					`{ball.name}: the path flies past the touch ({stopT - T0})`
				)
				local n = math.ceil((stopT - T0) * fps) + 20
				local w = ReplayTrack.writer({
					roundId = 1,
					mode = "Bots",
					scoreBefore = { A = 0, B = 0 },
					actors = { { key = "p1", name = "Human", team = "A", isBot = false, rigTemplate = "p1" } },
				})
				local gs: { number } = {}
				for k = 1, n do
					local g = T0 + (k - 1) * dt
					gs[k] = g
					local pos = if k == 1
						then Vector3.new(5, 8, 0) -- the old ball (the touch's path is fired after this sample)
						elseif g >= land.landTime then land.landPos
						else Trajectory.positionAt(traj, g) -- the check track (exact enough; past a break it is unused here)
					w:frame(50 + (k - 1) * dt, g, { [1] = { cf = ROOT } }, pos)
					if k == 1 then
						w:event({ kind = "trajectory", data = ReplayTrack.encodeData(traj) })
					end
				end
				local track = ReplayTrack.read(
					w:finish({ scoreAfter = { A = 1, B = 0 }, winner = "A", ending = "kill" })
				)
				local cache = ReplayView.ballCache(track)
				expect.equal(
					ReplayView.drawnPath(cache, 1, gs[1]),
					nil,
					`{ball.name}: frame 1 shows the old ball`
				)
				-- replay-stepped vs live on the same path at the same times
				local function run(st: ReceiveContact.FrameState, from: number, out: { [number]: any })
					for k = from, n do
						local path = ReplayView.drawnPath(cache, k, gs[k])
						local f = if path then ReceiveContact.frame(st, path, gs[k], dt, ROOT, R, P) else nil
						out[k] = if f then { w = f.w, tc = f.tc, target = f.target, bw = f.bw } else false
					end
				end
				local rep: ReceiveContact.FrameState = {}
				local live: ReceiveContact.FrameState = {}
				local outRep: { [number]: any } = {}
				run(rep, 2, outRep)
				local truth = ReceiveContact.predict(traj, T0, sweet, P) :: ReceiveContact.Contact
				local touchK = math.ceil((truth.tc - T0) * fps - 1e-9) + 1
				local fullAtTouch = false
				for k = 2, n do
					local g = gs[k]
					local lf = if g < stopT then ReceiveContact.frame(live, traj, g, dt, ROOT, R, P) else nil
					local o = outRep[k]
					if lf == nil then
						expect.equal(o, false, `{ball.name} frame {k}: no layer where live has none`)
					else
						expect.truthy(o ~= false, `{ball.name} frame {k}: the replay has the layer`)
						expect.near(o.w, lf.w, 1e-3, `{ball.name} frame {k}: w`)
						expect.near(o.tc, lf.tc, 1e-3, `{ball.name} frame {k}: tc`)
						expect.near(o.bw, lf.bw, 1e-3, `{ball.name} frame {k}: body weight`)
						expect.vecNear(o.target, lf.target, 0.01, `{ball.name} frame {k}: target`)
						if k == touchK then
							fullAtTouch = o.w > 1 - 1e-6
						end
					end
					if g >= stopT then
						expect.equal(
							ReplayView.drawnPath(cache, k, g),
							nil,
							`{ball.name} frame {k}: landed / broke: no path`
						)
					end
				end
				expect.truthy(fullAtTouch, `{ball.name}: full weight on the touch frame {touchK}`)
				-- seek = play: a checkpoint of rc mid-approach, restored, replays the rest exactly
				local j = touchK - 10
				local again: ReceiveContact.FrameState = {}
				local outA: { [number]: any } = {}
				for k = 2, j do
					local path = ReplayView.drawnPath(cache, k, gs[k])
					if path then
						ReceiveContact.frame(again, path, gs[k], dt, ROOT, R, P)
					end
				end
				local snap = AnimCheckpoint.capture({ rc = again }, { "rc" })
				again.tc, again.pc, again.spring = nil, nil, nil -- the live state moves on / is reset by a seek
				local holder: { [string]: any } = {}
				AnimCheckpoint.apply(holder, snap, { "rc" })
				run(holder.rc, j + 1, outA)
				for k = j + 1, n do
					local a, b = outA[k], outRep[k]
					if a == false or b == false then
						expect.equal(a, b, `{ball.name} frame {k}: restored = played (layer on / off)`)
					else
						expect.equal(a.w, b.w, `{ball.name} frame {k}: restored w = played`)
						expect.equal(a.tc, b.tc, `{ball.name} frame {k}: restored tc = played`)
						expect.equal(a.target, b.target, `{ball.name} frame {k}: restored target = played`)
					end
				end
			end
		end
	)

	test("row 46 (T-208 item 4): footwork by distance and time; the shuffle's planted feet", function()
		-- the kinds
		expect.equal(ReceiveContact.footwork(0.5, 1, P).kind, "None", "inside NoStep: no step")
		expect.equal(ReceiveContact.footwork(0 / 0, 1, P).kind, "None", "NaN: no step")
		expect.equal(
			ReceiveContact.footwork(2, 1, P).kind,
			"Step",
			"inside OneStep (OneStepClose 0): the lunge"
		)
		-- A-216 item 2: with OneStepClose 1, inside OneStep with the lead: one step-close pair (row 46b); no lead: the lunge
		local Po: ReceiveContact.Params = table.clone(P)
		Po.OneStepClose = 1
		expect.equal(
			ReceiveContact.footwork(2, 1, Po).kind,
			"Shuffle",
			"OneStepClose 1, with time: one step-close"
		)
		expect.equal(ReceiveContact.footwork(2, 1, Po).pairs, 1, "OneStepClose 1, with time: one pair")
		expect.equal(
			ReceiveContact.footwork(2, P.ShuffleTime - 0.01, Po).kind,
			"Step",
			"OneStepClose 1, no time: the lunge"
		)
		expect.equal(
			ReceiveContact.footwork(4, P.ShuffleTime - 0.01, P).kind,
			"Step",
			"no time: the lunge alone"
		)
		local fw = ReceiveContact.footwork(-6, 1, P)
		expect.equal(fw.kind, "Shuffle", "wide with time: the shuffle")
		expect.equal(fw.side, "Left", "ball side")
		expect.near(fw.travel, -math.min(6 - P.NoStep, P.Travel), 1e-9, "travel capped at Travel")
		expect.equal(fw.steps[1].foot, "Left", "ball-side foot first")
		expect.equal(fw.steps[2].foot, "Right", "far foot closes")
		expect.equal(fw.steps[3].foot, "Left", "ball-side again")
		local cases = 0
		for _, d in { 3.2, -3.2, 4.5, -4.5, 6, -8 } do
			for _, lead in { P.ShuffleTime, 0.8, 1.2 } do
				local f = ReceiveContact.footwork(d, lead, P)
				expect.equal(f.kind, "Shuffle", `d {d} lead {lead}`)
				expect.near(
					f.travel,
					math.sign(d) * math.min(math.abs(d) - P.NoStep, P.Travel),
					1e-9,
					"travel"
				)
				expect.truthy(math.abs(f.travel) <= P.Travel + 1e-9, "travel <= Travel")
				local still = lead - P.StepStop
				expect.truthy(
					f.steps[#f.steps].t1 <= still + 1e-9,
					`d {d} lead {lead}: feet still by lead - StepStop`
				)
				local backAt = lead + 0.3
				local done = backAt + #f.back * f.stepTime
				local S = ReceiveContact.NominalStance
				for _, fps in FPS do
					cases += 1
					local dt = 1 / fps
					local prev: ReceiveContact.FeetAt? = nil
					local t = 0
					while t <= done + 0.2 do
						local a = ReceiveContact.footworkAt(f, t, backAt)
						local tag = `d {d} lead {lead} @ {fps} t {string.format("%.3f", t)}`
						expect.truthy(
							a.lift.Left <= 0 or a.lift.Right <= 0,
							`{tag}: one foot in the air at a time`
						)
						-- A-212: the feet's gap breathes (wide -> close -> stance) but never under the hips' width
						local gap = S.width + a.feet.Right - a.feet.Left
						expect.truthy(
							gap >= S.narrow - 1e-9 and gap <= S.wide + 1e-9,
							`{tag}: the feet never cross (gap {gap})`
						)
						expect.near(
							a.hips,
							(a.feet.Left + a.feet.Right) / 2,
							1e-9,
							`{tag}: hips = the feet's mean (float32 offsets)`
						)
						if prev then
							for _, foot in { "Left", "Right" } do
								if prev.lift[foot] <= 0 and a.lift[foot] <= 0 then
									expect.truthy(
										math.abs(a.feet[foot] - prev.feet[foot]) <= 0.03,
										`{tag} {foot}: the planted foot never skates`
									)
								end
							end
							expect.truthy(
								math.abs(a.hips - prev.hips) <= P.HipSpeed * dt + 1e-6,
								`{tag}: the hips move <= HipSpeed ({(a.hips - prev.hips) / dt})`
							)
						end
						if t >= still and t <= backAt then
							expect.truthy(a.planted, `{tag}: planted from lead - StepStop to the hold's end`)
							expect.near(a.hips, f.travel, 1e-9, `{tag}: the body is travel out`)
						end
						if t >= done then
							expect.near(a.feet.Left, 0, 1e-9, `{tag}: stepped back (Left)`)
							expect.near(a.feet.Right, 0, 1e-9, `{tag}: stepped back (Right)`)
						end
						prev = a
						t += dt
					end
				end
			end
		end
		print(`[T-208] footwork: {cases} shuffle runs (6 distances x 3 leads x 30 / 60 / 144)`)
	end)
	-- A-216 item 2 (SIDE_RECEIVE.md §1 item 5: "about 1 m: one step with the ball-side foot, the far foot closes"): every
	-- one-step ball (NoStep < |d| <= OneStep) with the lead takes exactly one step-close pair on footwork's own path
	-- (ball-side out, far foot closes, ball-side back to the stance width), travel <= |d| - NoStep and the whole pair's
	-- room when it fits at HipSpeed; planted, never crossing, still from lead - StepStop, the step back home; no lead:
	-- the lunge. Mutant (A-216 m1): the pair count not forced to 1 -> |d| 3.0 plans 2 pairs (this row fails).
	test(
		"row 46b (A-216 item 2): with OneStepClose 1 one-step balls take a single step-close pair at 30 / 60 / 144",
		function()
			expect.equal(Config.Anim.ReceiveContact.OneStepClose, 1, "flipped to 1 (A-243)")
			expect.equal(ReceiveContact.footwork(2.0, 1.2, P).kind, "Step", "OneStepClose 0: the lunge")
			local P: ReceiveContact.Params = table.clone(P)
			P.OneStepClose = 1
			local S = ReceiveContact.NominalStance
			local room = S.wide - S.narrow
			local cases, lines = 0, {}
			for _, d in { 1.05, -1.05, 1.5, -1.5, 2.0, -2.0, 2.5, -2.5, 2.75, -2.75, 3.0, -3.0 } do
				expect.equal(
					ReceiveContact.footwork(d, P.ShuffleTime - 1e-3, P).kind,
					"Step",
					`d {d}: no lead -> the lunge`
				)
				for _, lead in { P.ShuffleTime, 0.8, 1.2 } do
					local f = ReceiveContact.footwork(d, lead, P)
					local tag0 = `d {d} lead {lead}`
					expect.equal(f.kind, "Shuffle", `{tag0}: step-close`)
					expect.equal(f.pairs, 1, `{tag0}: one pair`)
					expect.equal(#f.steps, 3, `{tag0}: out, close, back to the stance width`)
					expect.equal(f.side, if d < 0 then "Left" else "Right", `{tag0}: side`)
					expect.equal(f.steps[1].foot, f.side, `{tag0}: ball-side foot first`)
					expect.equal(
						f.steps[2].foot,
						if d < 0 then "Right" else "Left",
						`{tag0}: far foot closes`
					)
					expect.truthy(math.sign(f.travel) == math.sign(d), `{tag0}: travel toward the ball`)
					local want = math.min(math.abs(d) - P.NoStep, room)
					expect.truthy(
						math.abs(f.travel) <= math.abs(d) - P.NoStep + 1e-9,
						`{tag0}: travel <= |d| - NoStep`
					)
					-- the whole pair (or |d| - NoStep) unless HipSpeed shortens it (k = 1: g <= HipSpeed x st / 0.75)
					expect.truthy(
						math.abs(f.travel) >= math.min(want, P.HipSpeed * f.stepTime / 0.75) - 1e-9,
						`{tag0}: travel {f.travel} (want {want})`
					)
					expect.truthy(
						0.75 * f.stride / f.stepTime <= P.HipSpeed + 1e-6,
						`{tag0}: the hips <= HipSpeed (peak {0.75 * f.stride / f.stepTime})`
					)
					expect.truthy(
						f.steps[#f.steps].t1 <= lead - P.StepStop + 1e-9,
						`{tag0}: still by lead - StepStop`
					)
					expect.truthy(
						f.close >= S.narrow - 1e-9,
						`{tag0}: the close never narrower than the hips`
					)
					if lead == 0.8 then
						table.insert(
							lines,
							string.format(
								"  d %+5.2f: travel %+.3f (|d| - NoStep %.3f) wide %.3f close %.3f stride %.3f step %.3f s",
								d,
								f.travel,
								math.abs(d) - P.NoStep,
								f.wide,
								f.close,
								f.stride,
								f.stepTime
							)
						)
					end
					local backAt = lead + 0.3
					local done = backAt + #f.back * f.stepTime
					for _, fps in FPS do
						cases += 1
						local dt = 1 / fps
						local prev: ReceiveContact.FeetAt? = nil
						local t = 0
						while t <= done + 0.2 do
							local a = ReceiveContact.footworkAt(f, t, backAt)
							local tag = `{tag0} @ {fps} t {string.format("%.3f", t)}`
							expect.truthy(
								a.lift.Left <= 0 or a.lift.Right <= 0,
								`{tag}: one foot in the air at a time`
							)
							local gap = S.width + a.feet.Right - a.feet.Left
							expect.truthy(
								gap >= S.narrow - 1e-9 and gap <= S.wide + 1e-9,
								`{tag}: the feet never cross (gap {gap})`
							)
							if prev then
								for _, foot in { "Left", "Right" } do
									if prev.lift[foot] <= 0 and a.lift[foot] <= 0 then
										expect.truthy(
											math.abs(a.feet[foot] - prev.feet[foot]) <= 0.03,
											`{tag} {foot}: the planted foot never skates`
										)
									end
								end
								expect.truthy(
									math.abs(a.hips - prev.hips) <= P.HipSpeed * dt + 1e-6,
									`{tag}: the hips move <= HipSpeed`
								)
							end
							if t >= lead - P.StepStop and t <= backAt then
								expect.truthy(
									a.planted,
									`{tag}: planted from lead - StepStop to the hold's end`
								)
								expect.near(a.hips, f.travel, 1e-9, `{tag}: the body is travel out`)
							end
							if t >= done then
								expect.near(a.feet.Left, 0, 1e-9, `{tag}: stepped back (Left)`)
								expect.near(a.feet.Right, 0, 1e-9, `{tag}: stepped back (Right)`)
							end
							prev = a
							t += dt
						end
					end
				end
			end
			print(
				`[A-216] row 46b: {cases} one-step runs (12 distances x 3 leads x 30 / 60 / 144); lead 0.8:\n`
					.. table.concat(lines, "\n")
			)
		end
	)
	test("row 45 (T-202 part 2c replay path): the wiring", function()
		local ba = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local rc = fs.readFile("src/client/Controllers/ReplayController.luau")
		local function has(src: string, needle: string)
			expect.truthy(string.find(src, needle, 1, true) ~= nil, `has {needle}`)
		end
		has(ba, "local traj = if r.pathAt then r.pathAt(k) else nil")
		has(ba, "local path: DrawnPath? = if traj then { traj = traj, t = f.gameT } else nil")
		has(ba, "stepCharacter(rig.st, false, f.gameT, dt, ball, ballVel, path)")
		has(ba, "pathAt = pathAt,")
		local th = string.find(ba, "local function throttled(st: CharState): boolean", 1, true) :: number
		local kind = string.find(ba, 'if st.source.kind ~= "live" then\n\t\t', th, true)
		local ev = string.find(ba, "a.EvaluationThrottled", th, true) :: number
		expect.truthy(kind ~= nil and (kind :: number) < ev, "a replay rig never takes the throttle skip")
		has(rc, "ReplayView.drawnPath(cache, k, frame.gameT)")
	end)

	-- R-212: the pre-started shot's exit
	test(
		"row 47 (R-212): prestartState around the keep bound at 30 / 60 / 144; disarmed / new path / bad input",
		function()
			local bad = {}
			local switchAt: { number } = {}
			for _, fps in FPS do
				local dt = 1 / fps
				local preTc = T0 + 0.5 + dt * 0.37 -- off the frame grid
				local bound = preTc + P.PrestartKeep
				local first = math.floor((bound - T0) / dt) -- the last frame at or before the bound
				local dropped: number? = nil
				for k = first - 3, first + 3 do
					local now = T0 + k * dt
					local s = ReceiveContact.prestartState(preTc, now, P, true, true)
					local want = if now > bound then "drop" else "keep"
					if s ~= want then
						table.insert(bad, `{fps} fps frame {k - first}: {s}, want {want}`)
					end
					-- the touch's keep and the exit agree on the late edge: a shot is dropped only once no touch keeps it
					if s == "drop" and ReceiveContact.keepPrestart(preTc, now, P) then
						table.insert(bad, `{fps} fps frame {k - first}: dropped while a touch would keep it`)
					end
					if s == "drop" and dropped == nil then
						dropped = now
					end
					-- disarmed / a new path drop on that very frame, before the bound too
					if ReceiveContact.prestartState(preTc, now, P, false, true) ~= "drop" then
						table.insert(bad, `{fps} fps frame {k - first}: disarmed kept`)
					end
					if ReceiveContact.prestartState(preTc, now, P, true, false) ~= "drop" then
						table.insert(bad, `{fps} fps frame {k - first}: a new path kept`)
					end
				end
				if dropped == nil then
					table.insert(bad, `{fps} fps: never dropped`)
				else
					local late = (dropped :: number) - bound
					if not (late > 0 and late <= dt + 1e-9) then
						table.insert(bad, `{fps} fps: dropped {late} s after the bound (want (0, {dt}])`)
					end
					table.insert(switchAt, dropped :: number)
				end
			end
			expect.truthy(#bad == 0, `{#bad} failed: ` .. table.concat(bad, "; "))
			-- class F: the switch time in seconds differs by at most one (30 fps) frame across the rates
			local lo, hi = math.huge, -math.huge
			for _, at in switchAt do
				lo, hi = math.min(lo, at), math.max(hi, at)
			end
			expect.truthy(hi - lo <= 1 / 30 + 1e-9, `switch times spread {hi - lo} s`)
			expect.equal(ReceiveContact.prestartState(nil, T0, P, true, true), "drop", "nil preTc")
			expect.equal(ReceiveContact.prestartState(0 / 0, T0, P, true, true), "drop", "NaN preTc")
			expect.equal(ReceiveContact.prestartState(T0, 0 / 0, P, true, true), "drop", "NaN now")
			expect.equal(
				ReceiveContact.prestartState(T0, T0, P, true, true),
				"keep",
				"on the contact, armed, same path"
			)
		end
	)

	-- the Receive shot (Config keys) sampled from the Stance hold, as BodyAnimator's sampleOneShot does for a shot that
	-- starts on the hold (@from = @hold = Stance); live seconds `ts` into the shot (the default duration: rate 1)
	local RECEIVE_DEF = Config.Anim.OneShots.Receive
	local STANCE = PoseMath.expand(Config.Anim.Poses.Stance)
	local function receiveAt(ts: number): PoseMath.Pose
		local keys: { PoseMath.Key } = {}
		for i, k in RECEIVE_DEF.Keys do
			local pose = if k.pose == "@from" or k.pose == "@hold"
				then STANCE
				else PoseMath.expand(Config.Anim.Poses[k.pose])
			keys[i] = { t = k.t, pose = pose, easing = k.Easing }
		end
		return PoseMath.sampleKeys(
			keys,
			ts,
			RECEIVE_DEF.Delays,
			RECEIVE_DEF.Easing,
			RECEIVE_DEF.Ends,
			RECEIVE_DEF.Slerp,
			nil,
			nil
		)
	end
	-- the largest joint rotation between two poses (degrees)
	local function maxStep(a: PoseMath.Pose, b: PoseMath.Pose): (number, string)
		local worst, at = 0, "-"
		local names: { [string]: boolean } = {}
		for n in a do
			names[n] = true
		end
		for n in b do
			names[n] = true
		end
		local empty: any = {}
		for n in names do
			local ca = PoseMath.toCFrame(n, (a :: any)[n] or empty)
			local cb = PoseMath.toCFrame(n, (b :: any)[n] or empty)
			local _, ang = (ca:Inverse() * cb):ToAxisAngle()
			local deg = math.deg(math.abs(ang))
			if deg > worst then
				worst, at = deg, n
			end
		end
		return worst, at
	end

	test(
		"row 48 (R-212): a teammate's re-hit before the contact drops the pre-started shot into the hold",
		function()
			local bad = {}
			local lines = {}
			local blendIn = Config.Anim.BlendIn
			for _, fps in FPS do
				local dt = 1 / fps
				for _, ball in STUDIO_BALLS do
					local name, side, y = ball[1] :: string, ball[2] :: number, ball[3] :: number
					local p0 = ROOT * Vector3.new(side / 2, 5, -18)
					local target = ROOT * Vector3.new(side, y, -1.4)
					local traj = Trajectory.new(p0, (target - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
					for _, lead in { 0.02, 0.2 } do
						local st: ReceiveContact.FrameState = {}
						local start: number?, pre: number?, preTraj: Trajectory.Trajectory? = nil, nil, nil
						local rehit: Trajectory.Trajectory? = nil
						local dropAt: number? = nil
						local dropFrom: PoseMath.Pose = STANCE -- the hold's re-blend start (holdFrom)
						local shown: PoseMath.Pose = STANCE -- what the rig shows (BodyAnimator's st.output)
						local worst, worstAt = 0, "-"
						local done = false
						for i = 0, math.floor(1.3 * fps) do
							local t = T0 + i * dt
							-- the teammate's touch: the drawn path is replaced from the first frame at or past tcLive - lead
							if pre and rehit == nil and t >= (pre :: number) - lead then
								rehit = Trajectory.new(
									Trajectory.positionAt(traj, t),
									Vector3.new(0, 30, 0),
									t,
									nil,
									G,
									0
								)
							end
							local path = rehit or traj
							-- the exit runs before the shot is sampled (stepCharacter)
							if start and not dropAt then
								local s = ReceiveContact.prestartState(pre, t, P, true, path == preTraj)
								if s == "drop" then
									dropAt, dropFrom = t, shown
								end
							end
							local pose: PoseMath.Pose
							if dropAt then
								-- R-139's exit: the hold re-blends from what was shown (holdFrom = output), QuadOut over BlendIn
								local k = PoseMath.ease("QuadOut", (t - (dropAt :: number)) / blendIn)
								pose = PoseMath.lerpPose(dropFrom, STANCE, k)
							elseif start then
								pose = receiveAt(t - (start :: number))
							else
								pose = STANCE
							end
							if dropAt then
								-- the step from the frame before, in degrees per 1/60 s
								local step, at = maxStep(shown, pose)
								local per60 = step / (dt * 60)
								if per60 > worst then
									worst, worstAt = per60, at
								end
								if t - (dropAt :: number) >= blendIn then
									done = true
									break
								end
							end
							shown = pose
							if not start and not rehit then
								local entryT =
									ReceiveContact.entryTime(traj, t, ROOT, 1, P.Horizon, P.ScanStep)
								local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, P, entryT)
								if f and entryT then
									local s0 = ReceiveContact.prestartAt(f.tc, t, KEY_T, dt)
									if s0 then
										start, pre, preTraj = s0, f.tc, traj
									end
								end
							end
						end
						if lead == 0.02 then
							if not start then
								table.insert(bad, `{name} @ {fps}: no pre-start`)
							elseif not dropAt then
								table.insert(bad, `{name} @ {fps}: the re-hit didn't drop the shot`)
							elseif (dropAt :: number) - ((pre :: number) - lead) > dt + 1e-9 then
								table.insert(
									bad,
									`{name} @ {fps}: dropped {(dropAt :: number) - (pre :: number)} s after tcLive`
								)
							elseif not done then
								table.insert(bad, `{name} @ {fps}: the blend back didn't finish`)
							elseif worst > 12 + 1e-6 then
								table.insert(
									bad,
									`{name} @ {fps}: {worst} deg per 1/60 s on {worstAt} after the drop`
								)
							end
							if fps == 60 then
								table.insert(lines, string.format("%s %.1f", name, worst))
							end
						elseif start and dropAt and (dropAt :: number) < (start :: number) then
							table.insert(bad, `{name} @ {fps}: dropped before any pre-start`)
						end
					end
				end
			end
			print(
				"[ReceiveContact] row 48 @ 60 (worst joint step after the drop, deg / frame): "
					.. table.concat(lines, "; ")
			)
			expect.truthy(#bad == 0, `{#bad} failed: ` .. table.concat(bad, "; "))
		end
	)

	test(
		"row 49 (R-212): the wiring: the pre-start's trajectory stamp and the exit before the shot is sampled",
		function()
			local ba = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local function has(needle: string)
				expect.truthy(string.find(ba, needle, 1, true) ~= nil, `BodyAnimator has {needle}`)
			end
			has("started.preTraj = path.traj -- R-212")
			has("ReceiveContact.prestartState(shot.pre, now, rcP, armed, sameTraj)")
			has("local sameTraj = path ~= nil and shot.preTraj ~= nil and path.traj == shot.preTraj")
			has("dropPrestart(st, now, ownArmedLeft ~= nil, path)")
			has("local ownArmedLeft = if isLocal then ActionController:GetArmedReceiveLeft() else nil")
			-- the exit re-blends the hold from what is shown, with no hit-stop
			local fnAt = string.find(ba, "local function dropPrestart(", 1, true) :: number
			local fnEnd = string.find(ba, "\nend\n", fnAt, true) :: number
			local body = string.sub(ba, fnAt, fnEnd)
			expect.truthy(string.find(body, "st.oneShot = nil", 1, true) ~= nil, "the shot ends")
			expect.truthy(string.find(body, "st.holdFrom = st.output", 1, true) ~= nil, "from what is shown")
			expect.truthy(
				string.find(body, "st.holdSwitch = now", 1, true) ~= nil,
				"the hold re-blends from now"
			)
			expect.truthy(string.find(body, "newStop", 1, true) == nil, "no hit-stop on a drop")
			-- the call comes before the one-shot is sampled in stepCharacter
			local call = string.find(ba, "dropPrestart(st, now, ownArmedLeft", 1, true) :: number
			local sample =
				string.find(ba, "local sampled = sampleOneShot(shot, holdOut, now)", 1, true) :: number
			expect.truthy(call < sample, "the exit runs before the shot is sampled")
		end
	)

	-- T-208 part A step 1 (Coder A): the rigid platform in the receive layer (ArmReach.rigidReceive, Anim.ReceiveContact.Rigid)
	do
		local function spacing(torso: CFrame, q: PoseMath.Pose): number
			return (ArmReach.handPos("Left", torso, q, RIG) - ArmReach.handPos("Right", torso, q, RIG)).Magnitude
		end
		local function ankles(q: PoseMath.Pose): any
			return PoseMath.anklePoints(q, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
		end
		local function applyAll(q: PoseMath.Pose, solved: { [string]: { number } }, w: number): PoseMath.Pose
			local out = q
			for _, side in ArmReach.Arms.Receive do
				local a = solved[side]
				out = ArmReach.apply(out, side, a[1], a[2], a[3], a[4], w)
			end
			return out
		end

		test("row 50 (T-208 part A): rigidCaps = the hip room net of the body layer's own shift", function()
			local c0 = ReceiveContact.rigidCaps(nil, P)
			expect.near(c0.side, P.HipShift, 1e-9, "no body shift: side = HipShift")
			expect.near(c0.back, P.HipBack, 1e-9, "back = HipBack")
			expect.near(c0.fore, P.ForeHips, 1e-9, "fore = ForeHips")
			expect.near(c0.down, P.DropMax, 1e-9, "down = DropMax")
			expect.near(c0.up, math.max(P.HipUp, 0), 1e-9, "up = HipUp")
			local c1 = ReceiveContact.rigidCaps(Vector3.new(-0.4, -0.3, 0.2), P)
			expect.near(c1.side, P.HipShift - 0.4, 1e-6, "the body's |X| comes off the side room")
			expect.near(c1.back, P.HipBack - 0.2, 1e-6, "the body's back shift comes off the back room")
			expect.near(c1.fore, P.ForeHips, 1e-6, "a back shift leaves the fore room")
			expect.near(c1.down, P.DropMax - 0.3, 1e-6, "the body's drop comes off the down room")
			local c2 = ReceiveContact.rigidCaps(Vector3.new(5, -5, -5), P)
			expect.truthy(c2.side == 0 and c2.down == 0 and c2.fore == 0, "used up: 0, never negative")
			local c3 = ReceiveContact.rigidCaps(Vector3.new(0 / 0, 0, 0), P)
			expect.truthy(c3.side == 0, "NaN: no room")
		end)

		test(
			"row 51 (T-208 part A): row 24's grid at full weight, per-hand vs rigid: the shape whole, the feet planted, "
				.. "the hips inside the caps",
			function()
				local box, size = TouchMath.receiveBox(ROOT, 1)
				local sweet = ReceiveContact.sweetSpot(ROOT, P)
				local h = size / 2 + Vector3.new(R, R, R)
				local vIn = Vector3.new(-30, -12, 0)
				local n, perHand, rigid, rigidCheat, sumHand, sumRigid = 0, 0, 0, 0, 0, 0
				local worstSpacing, worstElbow, worstFoot, worstShift = 0, 0, 0, 0
				local costHand, costRigid = 0, 0 -- R-216: the cost readout (printed, not asserted)
				local legsR = {
					hipHalfWidth = LEGS.hipHalfWidth,
					thigh = LEGS.thigh,
					shin = LEGS.shin,
					reach = LEGS.reach,
				}
				for i = 0, 8 do
					for j = 0, 2 do
						for k = 0, 8 do
							local pt = box
								* Vector3.new((-1 + i / 4) * h.X, (-1 + j) * h.Y, (-1 + k / 4) * h.Z)
							local d = ROOT:VectorToObjectSpace(pt - sweet)
							local b = ReceiveContact.budget(d, P)
							local layered, info = ReceiveContact.body(
								STANCE,
								b,
								ReceiveContact.zonesFor(b, d, P),
								1,
								LEGS,
								nil,
								P
							)
							local need = math.clamp(
								Vector3.new(b.spine.X, 0, b.spine.Z).Magnitude / ReceiveContact.leanReach(P),
								0,
								1
							)
							local leaned =
								ArmReach.lean("Receive", ROOT, layered, pt, RIG, P.MaxLean * need, 1)
							local target = ReceiveContact.platform(
								pt,
								vIn,
								ReceiveContact.passDir(ROOT, P),
								R,
								pt - ROOT.Position,
								false,
								P
							)
							local tag = `({i}, {j}, {k})`
							n += 1
							-- per-hand (today)
							local torsoA = ArmReach.torsoFrame(ROOT, leaned, RIG)
							local c0 = os.clock()
							local solvedA = ArmReach.solvePlatform(
								torsoA,
								leaned,
								target,
								RIG,
								SOFT,
								P.Proximal,
								P.Passes
							)
							costHand += os.clock() - c0
							local gA = (ArmReach.platformPoint(
								torsoA,
								applyAll(leaned, solvedA, 1),
								RIG,
								P.Proximal
							) - target).Magnitude
							-- rigid
							local bodyShift = if info then info.shift else nil
							local caps = ReceiveContact.rigidCaps(bodyShift, P)
							local c1 = os.clock()
							local body, solvedB, ri =
								ArmReach.rigidReceive(ROOT, leaned, target, RIG, P.Proximal, caps, legsR, 1)
							costRigid += os.clock() - c1
							local posed = applyAll(body, solvedB, 1)
							local torsoB = ArmReach.torsoFrame(ROOT, posed, RIG)
							local gB = (ArmReach.platformPoint(torsoB, posed, RIG, P.Proximal) - target).Magnitude
							expect.near(gB, ri.miss, 1e-3, `{tag}: the reported miss is the FK miss`)
							sumHand += gA
							sumRigid += gB
							perHand += if gA <= 0.15 then 1 else 0
							rigid += if gB <= 0.15 then 1 else 0
							rigidCheat += if gB <= 0.15 + P.CheatMax then 1 else 0
							-- the shape: spacing and elbows as the layered pose has them (the joined arms carried whole)
							local ds = math.abs(
								spacing(torsoB, posed)
									- spacing(ArmReach.torsoFrame(ROOT, leaned, RIG), leaned)
							)
							worstSpacing = math.max(worstSpacing, ds)
							for _, side in { "Left", "Right" } do
								local e0 = (leaned[side .. "Elbow"] or {}) :: PoseMath.JointPose
								local e1 = (posed[side .. "Elbow"] or {}) :: PoseMath.JointPose
								worstElbow = math.max(worstElbow, math.abs((e1.pitch or 0) - (e0.pitch or 0)))
							end
							-- the feet stay where the body layer put them
							local a0, a1 = ankles(leaned), ankles(body)
							for _, side in { "Left", "Right" } do
								worstFoot = math.max(worstFoot, (a1[side] - a0[side]).Magnitude)
							end
							-- the hips inside the caps (the rigid shift alone; pinFeet's drop may add down)
							local sh = ri.shift
							expect.truthy(
								math.abs(sh.X) <= caps.side + 1e-5
									and sh.Z <= caps.back + 1e-5
									and -sh.Z <= caps.fore + 1e-5
									and -sh.Y <= caps.down + 1e-5
									and sh.Y <= caps.up + 1e-5,
								`{tag}: shift {sh} inside the caps`
							)
							worstShift = math.max(worstShift, sh.Magnitude)
							expect.truthy(ri.skew <= ArmReach.SkewWarn, `{tag}: skew {ri.skew}`)
						end
					end
				end
				print(
					string.format(
						"[T-208 part A] row 51: %d box points (full weight, after the body layer + lean): platform within 0.15 "
							.. "per-hand %d (%.0f %%), rigid %d (%.0f %%), rigid + the 0.5 cheat %d (%.0f %%); mean gap %.2f "
							.. "-> %.2f; worst: spacing %.4f, elbow %.4f deg, ankle %.4f, rigid hip shift %.2f",
						n,
						perHand,
						100 * perHand / n,
						rigid,
						100 * rigid / n,
						rigidCheat,
						100 * rigidCheat / n,
						sumHand / n,
						sumRigid / n,
						worstSpacing,
						worstElbow,
						worstFoot,
						worstShift
					)
				)
				print(
					string.format(
						"[R-216] cost over row 51's %d points: solvePlatform %.1f us / call, rigidReceive %.1f us / call (%.1f x)",
						n,
						1e6 * costHand / n,
						1e6 * costRigid / n,
						costRigid / math.max(costHand, 1e-12)
					)
				)
				expect.truthy(worstSpacing <= 0.01, `the hand spacing is carried whole ({worstSpacing})`)
				expect.truthy(worstElbow <= 1e-6, `the elbows are carried whole ({worstElbow})`)
				expect.truthy(worstFoot <= 0.03, `the feet stay planted ({worstFoot})`)
			end
		)

		-- the 10 Studio balls driven frame by frame as BodyAnimator does with Rigid 1 (frame -> body -> lean ->
		-- rigidReceive (prev shift, HipSpeed x dt) -> limitAngles by stepLimit -> apply at f.w)
		test(
			"row 52 (T-208 part A): frame-driven at 30 / 60 / 144: hips <= HipSpeed, ankles planted, the joints' step a frame",
			function()
				local legsR = {
					hipHalfWidth = LEGS.hipHalfWidth,
					thigh = LEGS.thigh,
					shin = LEGS.shin,
					reach = LEGS.reach,
				}
				local base = ankles(STANCE)
				local stanceSpacing = spacing(ArmReach.torsoFrame(ROOT, STANCE, RIG), STANCE)
				local JOINTS = {
					"Root",
					"Waist",
					"LeftShoulder",
					"RightShoulder",
					"LeftElbow",
					"RightElbow",
					"LeftHip",
					"RightHip",
					"LeftKnee",
					"RightKnee",
				}
				local lines = {}
				for _, fps in FPS do
					local dt = 1 / fps
					local worstRate, worstFoot, worstJoint, worstJointName, worstGap = 0, 0, 0, "", 0
					local worstA, worstAName = 0, "" -- the same pipeline with today's per-hand solve (the baseline)
					local worstSpacing, worstSpacingLayer, worstElbow = 0, 0, 0 -- R-216
					for _, ball in STUDIO_BALLS do
						local side, y = ball[2] :: number, ball[3] :: number
						local p0 = ROOT * Vector3.new(side / 2, 5, -18)
						local aim = ROOT * Vector3.new(side, y, -1.4)
						local traj = Trajectory.new(p0, (aim - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
						local st: ReceiveContact.FrameState = {}
						local prev: ReceiveContact.BodyPrev? = nil
						local hip: Vector3 = Vector3.zero
						local solvedPrev: { [string]: { number } } = {}
						local lastPose: PoseMath.Pose? = nil
						local lastA: PoseMath.Pose? = nil
						local solvedPrevA: { [string]: { number } } = {}
						local bestDt = math.huge
						for i = 0, math.floor(1.1 * fps) do
							local t = T0 + i * dt
							local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, P)
							if f then
								local pose, info = ReceiveContact.body(
									STANCE,
									f.b,
									f.zones,
									f.bw,
									LEGS,
									base,
									P,
									prev,
									dt,
									f.gate
								)
								prev = if info
									then { shift = info.shift, want = info.want, pose = info.pose, w = info.w }
									else nil
								local need = math.clamp(
									Vector3.new(f.b.spine.X, 0, f.b.spine.Z).Magnitude
										/ ReceiveContact.leanReach(P),
									0,
									1
								)
								local leaned =
									ArmReach.lean("Receive", ROOT, pose, f.target, RIG, P.MaxLean * need, f.w)
								local body, solved, ri = ArmReach.rigidReceive(
									ROOT,
									leaned,
									f.target,
									RIG,
									P.Proximal,
									ReceiveContact.rigidCaps(if info then info.shift else nil, P),
									legsR,
									f.w,
									hip,
									P.HipSpeed * dt
								)
								worstRate = math.max(worstRate, (ri.shift - hip).Magnitude / dt)
								hip = ri.shift
								local cap = ReceiveContact.stepLimit(dt, t, f.tc, P)
								solved = ReceiveContact.limitPair(solvedPrev, solved, cap) -- R-216
								solvedPrev = solved
								local posed = applyAll(body, solved, f.w)
								if f.w >= 0.5 then
									-- R-216: the joined shape on every frame the platform is really on (A-206)
									local torso = ArmReach.torsoFrame(ROOT, posed, RIG)
									local sp = spacing(torso, posed)
									worstSpacing = math.max(worstSpacing, math.abs(sp - stanceSpacing))
									worstSpacingLayer = math.max(
										worstSpacingLayer,
										math.abs(sp - spacing(ArmReach.torsoFrame(ROOT, leaned, RIG), leaned))
									)
									local le = (posed.LeftElbow or {}) :: PoseMath.JointPose
									local re = (posed.RightElbow or {}) :: PoseMath.JointPose
									worstElbow =
										math.max(worstElbow, math.abs((le.pitch or 0) - (re.pitch or 0)))
								end
								local a0, a1 = ankles(leaned), ankles(body)
								for _, s in { "Left", "Right" } do
									worstFoot = math.max(worstFoot, (a1[s] - a0[s]).Magnitude)
								end
								if lastPose then
									-- the whole layer's step (body + lean + rigid hips + arms), per 1/60 s
									for _, j in JOINTS do
										local step = PoseGuard.jointStep(j, (lastPose :: any)[j], posed[j])
											/ (dt * 60)
										if step > worstJoint then
											worstJoint, worstJointName = step, `{ball[1]} {j}`
										end
									end
								end
								lastPose = posed
								-- baseline: per-hand solvePlatform on the same layered + leaned pose
								local torsoA = ArmReach.torsoFrame(ROOT, leaned, RIG)
								local solvedA = ArmReach.solvePlatform(
									torsoA,
									leaned,
									f.target,
									RIG,
									SOFT,
									P.Proximal,
									P.Passes,
									solvedPrevA
								)
								for _, s in ArmReach.Arms.Receive do
									solvedA[s] = ReceiveContact.limitAngles(solvedPrevA[s], solvedA[s], cap)
								end
								solvedPrevA = solvedA
								local posedA = applyAll(leaned, solvedA, f.w)
								if lastA then
									for _, j in JOINTS do
										local step = PoseGuard.jointStep(j, (lastA :: any)[j], posedA[j])
											/ (dt * 60)
										if step > worstA then
											worstA, worstAName = step, `{ball[1]} {j}`
										end
									end
								end
								lastA = posedA
								if math.abs(t - f.tc) < bestDt and f.w > 1e-3 then
									bestDt = math.abs(t - f.tc)
									local torso = ArmReach.torsoFrame(ROOT, posed, RIG)
									worstGap = math.max(
										worstGap,
										(ArmReach.platformPoint(torso, posed, RIG, P.Proximal) - f.target).Magnitude
									)
								end
							end
						end
					end
					table.insert(
						lines,
						string.format(
							"%d fps: hips %.2f studs/s (cap %d), ankles %.4f, worst joint %.1f deg / (1/60 s) (%s; per-hand %.1f, %s), worst contact gap %.2f; "
								.. "w >= 0.5 shape: spacing drift %.4f vs stance (%.4f vs the layer), elbows L-R %.2e",
							fps,
							worstRate,
							P.HipSpeed,
							worstFoot,
							worstJoint,
							worstJointName,
							worstA,
							worstAName,
							worstGap,
							worstSpacing,
							worstSpacingLayer,
							worstElbow
						)
					)
					expect.truthy(worstRate <= P.HipSpeed + 1e-3, `{fps} fps: hips {worstRate} <= HipSpeed`)
					expect.truthy(worstSpacing <= 0.01, `{fps} fps: hand spacing kept ({worstSpacing})`)
					expect.truthy(worstElbow <= 1e-6, `{fps} fps: elbows equal ({worstElbow})`)
					expect.truthy(worstFoot <= 0.03, `{fps} fps: ankles planted ({worstFoot})`)
				end
				print("[T-208 part A] row 52: " .. table.concat(lines, "; "))
			end
		)

		test("row 52b (R-216): limitPair moves both arms one fraction", function()
			local function same(a: { number }, b: { number }, tol: number, msg: string)
				for i = 1, math.max(#a, #b) do
					expect.near(a[i], b[i], tol, `{msg} [{i}]`)
				end
			end
			local z = { 0, 0, 0, 0 }
			-- (a) equal deltas: as limitAngles (uniform magnitudes with the cap binding; any deltas with it not binding)
			local u = { 10, -10, 10, -10 }
			local pa = ReceiveContact.limitPair({ Left = z, Right = z }, { Left = u, Right = u }, 4)
			same(pa.Left, ReceiveContact.limitAngles(z, u, 4), 1e-12, "(a) binding, left")
			same(pa.Right, ReceiveContact.limitAngles(z, u, 4), 1e-12, "(a) binding, right")
			local v = { 3, -1, 0.5, 2 }
			local pb = ReceiveContact.limitPair({ Left = z, Right = z }, { Left = v, Right = v }, 4)
			same(pb.Left, ReceiveContact.limitAngles(z, v, 4), 1e-12, "(a) not binding")
			-- (b) one arm's delta 2 x the other's, the cap binding: both move the same fraction (0.25)
			local pc = ReceiveContact.limitPair(
				{ Left = z, Right = z },
				{ Left = { 8, 4, 0, -2 }, Right = { 4, 2, 0, -1 } },
				2
			)
			same(pc.Left, { 2, 1, 0, -0.5 }, 1e-12, "(b) left at 0.25")
			same(pc.Right, { 1, 0.5, 0, -0.25 }, 1e-12, "(b) right at 0.25")
			-- (d) nil prev: solved
			local sol = { Left = u, Right = v }
			expect.truthy(ReceiveContact.limitPair({}, sol, 1) == sol, "(d) no prev")
			expect.truthy(ReceiveContact.limitPair({ Left = z }, sol, 1) == sol, "(d) one arm's prev")
			-- (e) NaN: no move
			local nan = 0 / 0
			local pe = ReceiveContact.limitPair(
				{ Left = z, Right = z },
				{ Left = { nan, 1, 1, 1 }, Right = u },
				4
			)
			same(pe.Left, z, 0, "(e) NaN delta: left kept")
			same(pe.Right, z, 0, "(e) NaN delta: right kept")
			local pf = ReceiveContact.limitPair({ Left = z, Right = z }, { Left = u, Right = u }, nan)
			same(pf.Left, z, 0, "(e) NaN cap: kept")
			-- (c) a split prev (the per-hand solve) toward a joined target (rigidReceive's): the spacing moves toward
			-- the joined value every frame and never past it, the angles' gap shrinks by one fraction a frame
			local sweet = ReceiveContact.sweetSpot(ROOT, P)
			local legsR = {
				hipHalfWidth = LEGS.hipHalfWidth,
				thigh = LEGS.thigh,
				shin = LEGS.shin,
				reach = LEGS.reach,
			}
			local cases, lines = 0, {}
			for _, off in
				{ Vector3.new(-1.2, -0.6, 0), Vector3.new(1.4, 0.4, 0.3), Vector3.new(0.8, -1.0, -0.5) }
			do
				local target = sweet + ROOT:VectorToWorldSpace(off)
				local torso = ArmReach.torsoFrame(ROOT, STANCE, RIG)
				local split = ArmReach.solvePlatform(torso, STANCE, target, RIG, SOFT, P.Proximal, P.Passes)
				local body, joined = ArmReach.rigidReceive(
					ROOT,
					STANCE,
					target,
					RIG,
					P.Proximal,
					ReceiveContact.rigidCaps(nil, P),
					legsR,
					1
				)
				local function sp(s: { [string]: { number } }): number
					local q = applyAll(body, s, 1)
					return spacing(ArmReach.torsoFrame(ROOT, q, RIG), q)
				end
				local goal = sp(joined)
				local cur = split
				local gap0 = math.abs(sp(cur) - goal)
				local rises = 0
				local last = gap0
				local maxGap = 0
				for _, side in { "Left", "Right" } do
					for i, goalA in joined[side] do
						maxGap = math.max(maxGap, math.abs(split[side][i] - goalA))
					end
				end
				local frames = math.ceil(maxGap / 3) + 1
				for frame = 1, frames do
					local nxt = ReceiveContact.limitPair(cur, joined, 3)
					-- every angle of both arms closes by ONE fraction k and never passes its target
					local k: number? = nil
					for _, side in { "Left", "Right" } do
						for i, goalA in joined[side] do
							local r0, r1 = cur[side][i] - goalA, nxt[side][i] - goalA
							expect.truthy(
								math.abs(r1) <= math.abs(r0) + 1e-12 and (r1 * r0 >= 0),
								`(c) {off} frame {frame} {side}[{i}]: closer, never past`
							)
							if math.abs(r0) > 1e-6 then
								local ki = 1 - r1 / r0
								if k == nil then
									k = ki
								else
									expect.near(
										ki,
										k :: number,
										1e-6,
										`(c) {off} frame {frame}: one fraction`
									)
								end
							end
						end
					end
					cur = nxt
					local d = math.abs(sp(cur) - goal)
					rises += if d > last + 1e-9 then 1 else 0
					last = d
				end
				expect.truthy(last <= 1e-6, `(c) {off}: reaches the joined spacing ({last})`)
				cases += 1
				table.insert(
					lines,
					string.format(
						"%.3f -> %.2e in %d frames (largest angle gap %.1f deg; spacing rose on %d)",
						gap0,
						last,
						frames,
						maxGap,
						rises
					)
				)
			end
			print(
				"[R-216] row 52b (c): split -> joined, the spacing gap at cap 3 (angles close by one fraction; "
					.. "the spacing is not linear in them): "
					.. table.concat(lines, ", ")
			)
			expect.equal(cases, 3, "three split cases")
		end)

		-- R-216: the Rigid 0 -> 1 switch (Tune) after the reach has begun: one per-hand frame, then rigid with the per-hand
		-- solve as prev (split). limitPair closes it at the step limit, so the joined shape (row 52's bar) holds on every
		-- frame at w >= 0.5. A switch at w >= 0.5 itself can't be joined that frame (the step limit forbids the snap): its
		-- drift and the frames it takes to rejoin are printed (30 fps, 0.5 -> contact: not always enough frames).
		test("row 52c (R-216): Rigid switched on after the reach begins: joined at w >= 0.5", function()
			local legsR = {
				hipHalfWidth = LEGS.hipHalfWidth,
				thigh = LEGS.thigh,
				shin = LEGS.shin,
				reach = LEGS.reach,
			}
			local base = ankles(STANCE)
			local stanceSpacing = spacing(ArmReach.torsoFrame(ROOT, STANCE, RIG), STANCE)
			local lines = {}
			for _, fps in FPS do
				local dt = 1 / fps
				local worstHeavy, worstSwitch, worstFrames = 0, 0, 0
				local worstK = 0 -- the spread of the step fraction across the 8 angles (one fraction: 0)
				for _, ball in STUDIO_BALLS do
					local side, y = ball[2] :: number, ball[3] :: number
					local p0 = ROOT * Vector3.new(side / 2, 5, -18)
					local aim = ROOT * Vector3.new(side, y, -1.4)
					local traj = Trajectory.new(p0, (aim - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
					local st: ReceiveContact.FrameState = {}
					local prev: ReceiveContact.BodyPrev? = nil
					local hip = Vector3.zero
					local solvedPrev: { [string]: { number } } = {}
					local rigidOn = false
					local switched: number? = nil
					for i = 0, math.floor(1.1 * fps) do
						local t = T0 + i * dt
						local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, P)
						if f then
							local pose, info = ReceiveContact.body(
								STANCE,
								f.b,
								f.zones,
								f.bw,
								LEGS,
								base,
								P,
								prev,
								dt,
								f.gate
							)
							prev = if info
								then { shift = info.shift, want = info.want, pose = info.pose, w = info.w }
								else nil
							local need = math.clamp(
								Vector3.new(f.b.spine.X, 0, f.b.spine.Z).Magnitude
									/ ReceiveContact.leanReach(P),
								0,
								1
							)
							local leaned =
								ArmReach.lean("Receive", ROOT, pose, f.target, RIG, P.MaxLean * need, f.w)
							local cap = ReceiveContact.stepLimit(dt, t, f.tc, P)
							local body, solved = leaned, nil :: { [string]: { number } }?
							if not rigidOn and next(solvedPrev) ~= nil then
								rigidOn = true -- the Tune switch, this frame (one per-hand frame before it)
							end
							if rigidOn then
								local b2, s2, ri = ArmReach.rigidReceive(
									ROOT,
									leaned,
									f.target,
									RIG,
									P.Proximal,
									ReceiveContact.rigidCaps(if info then info.shift else nil, P),
									legsR,
									f.w,
									hip,
									P.HipSpeed * dt
								)
								hip = ri.shift
								body = b2
								solved = ReceiveContact.limitPair(solvedPrev, s2, cap)
								-- one fraction across both arms' 8 angles, never past this frame's joined target
								local out = solved :: { [string]: { number } }
								if solvedPrev.Left and solvedPrev.Right then
									local k: number? = nil
									for _, sd in { "Left", "Right" } do
										for j, goalA in s2[sd] do
											local r0, r1 = solvedPrev[sd][j] - goalA, out[sd][j] - goalA
											expect.truthy(
												r1 * r0 >= -1e-12,
												`{fps} fps {ball[1]}: never past`
											)
											if math.abs(r0) > 1e-6 then
												local kj = 1 - r1 / r0
												if k == nil then
													k = kj
												elseif math.abs(kj - (k :: number)) > worstK then
													worstK = math.abs(kj - (k :: number))
												end
											end
										end
									end
								end
							else
								local s1 = ArmReach.solvePlatform(
									ArmReach.torsoFrame(ROOT, leaned, RIG),
									leaned,
									f.target,
									RIG,
									SOFT,
									P.Proximal,
									P.Passes,
									solvedPrev
								)
								for _, s in ArmReach.Arms.Receive do
									s1[s] = ReceiveContact.limitAngles(solvedPrev[s], s1[s], cap)
								end
								solved = s1
							end
							local sv = solved :: { [string]: { number } }
							solvedPrev = sv
							if rigidOn then
								local posed = applyAll(body, sv, f.w)
								local drift = math.abs(
									spacing(ArmReach.torsoFrame(ROOT, posed, RIG), posed) - stanceSpacing
								)
								-- the solved arms themselves (at full weight): the split limitPair closes
								local full = applyAll(body, sv, 1)
								local fullDrift = math.abs(
									spacing(ArmReach.torsoFrame(ROOT, full, RIG), full) - stanceSpacing
								)
								if switched == nil then
									switched = i
									worstSwitch = math.max(worstSwitch, fullDrift)
								elseif fullDrift <= 0.01 and switched >= 0 then
									worstFrames = math.max(worstFrames, i - switched)
									switched = -1 -- rejoined
								end
								if f.w >= 0.5 then
									worstHeavy = math.max(worstHeavy, drift)
								end
								if t >= f.tc - 1e-9 then
									break
								end
							end
						end
					end
				end
				table.insert(
					lines,
					string.format(
						"%d fps: solved arms' drift at the switch %.4f, rejoined (<= 0.01) within %d frames, worst drift at w >= 0.5 %.2e, fraction spread %.1e",
						fps,
						worstSwitch,
						worstFrames,
						worstHeavy,
						worstK
					)
				)
				expect.truthy(worstHeavy <= 0.01, `{fps} fps: joined at w >= 0.5 ({worstHeavy})`)
				expect.truthy(worstK <= 1e-6, `{fps} fps: one step fraction for both arms ({worstK})`)
			end
			print("[R-216] row 52c: " .. table.concat(lines, "; "))
		end)

		-- R-216 fix 1: a throttled frame's body is the last hip shift on this frame's pose (hipsShifted), the same body
		-- rigidReceive gave with maxMove 0, so the shortcut changes no frame
		test(
			"row 52d (R-216): a skip frame's body = hipsShifted(pose, rcHip) = rigidReceive at maxMove 0",
			function()
				local legsR = {
					hipHalfWidth = LEGS.hipHalfWidth,
					thigh = LEGS.thigh,
					shin = LEGS.shin,
					reach = LEGS.reach,
				}
				local base = ankles(STANCE)
				local JOINTS =
					{ "Root", "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" }
				local dt, worst, frames = 1 / 60, 0, 0
				for _, ball in STUDIO_BALLS do
					local side, y = ball[2] :: number, ball[3] :: number
					local p0 = ROOT * Vector3.new(side / 2, 5, -18)
					local aim = ROOT * Vector3.new(side, y, -1.4)
					local traj = Trajectory.new(p0, (aim - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
					local st: ReceiveContact.FrameState = {}
					local prev: ReceiveContact.BodyPrev? = nil
					local hip = Vector3.zero
					for i = 0, 66 do
						local t = T0 + i * dt
						local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, P)
						if f then
							local pose, info = ReceiveContact.body(
								STANCE,
								f.b,
								f.zones,
								f.bw,
								LEGS,
								base,
								P,
								prev,
								dt,
								f.gate
							)
							prev = if info
								then { shift = info.shift, want = info.want, pose = info.pose, w = info.w }
								else nil
							local caps = ReceiveContact.rigidCaps(if info then info.shift else nil, P)
							local kept = ArmReach.rigidReceive(
								ROOT,
								pose,
								f.target,
								RIG,
								P.Proximal,
								caps,
								legsR,
								f.w,
								hip,
								0
							)
							local short = ArmReach.hipsShifted(pose, hip, legsR)
							for _, j in JOINTS do
								local a, b =
									((kept :: any)[j] or {}) :: PoseMath.JointPose,
									((short :: any)[j] or {}) :: PoseMath.JointPose
								worst = math.max(
									worst,
									math.abs((a.pitch or 0) - (b.pitch or 0)),
									math.abs((a.roll or 0) - (b.roll or 0)),
									math.abs((a.yaw or 0) - (b.yaw or 0)),
									((a.offset or Vector3.zero) - (b.offset or Vector3.zero)).Magnitude
								)
							end
							frames += 1
							local _, _, ri = ArmReach.rigidReceive(
								ROOT,
								pose,
								f.target,
								RIG,
								P.Proximal,
								caps,
								legsR,
								f.w,
								hip,
								P.HipSpeed * dt
							)
							hip = ri.shift
						end
					end
				end
				print(string.format("[R-216] row 52d: %d frames, worst joint difference %.2e", frames, worst))
				expect.truthy(frames > 100, "frames ran")
				expect.truthy(worst <= 1e-9, `skip body = rigidReceive at maxMove 0 ({worst})`)
			end
		)

		test("row 53 (T-208 part A): the wiring (source): flag, caps, let-go, warn-once", function()
			local ba = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local function has(needle: string)
				expect.truthy(string.find(ba, needle, 1, true) ~= nil, `BodyAnimator has {needle}`)
			end
			has("if rcP.Rigid >= 0.5 then")
			has("ArmReach.rigidReceive(")
			has("ReceiveContact.rigidCaps(bodyShift, rcP, bodyStep)")
			has("if skip then 0 else hipStep * dt") -- A-217 item 3 (b): the final Root offset <= HipStep a second
			has("k = st.rcK,") -- A-217 item 3 (a): k carried
			has("kMove = hipSpeed * dt,")
			has("root = st.rcRoot,")
			-- A-219 (2): the rigid hips hold the legs to max(legBar, the layered pose's own step)
			has("legs = st.rcLegs,")
			has("layered = st.rcLayered,")
			has("legBar = ReceiveContact.legBar(dt, rcP),")
			has("st.rcLayered = pose")
			has("st.rcLegs = pose -- A-219 (2)")
			has('"rcLegs", -- A-219 (2)')
			has("st.rcLegs, st.rcLayered = nil, nil")
			has("ArmReach.rigidLetGo(p, last, rigidLegs(), hipStep * dt, {") -- A-220: the let-go's Root at HipStep, carried
			-- A-220: a touch that holds no platform (the echo after the press was let go) doesn't stop the body's release,
			-- and the touch's hold ends into the let-go (the body kept at weight 0), not a dropped body
			has("if lastBody and bodyW <= 1e-4 and not bodyHeld then")
			has(
				"clearRc(st, true)\n\t\t\t\tlocal held = st.rcBody\n\t\t\t\tif held then\n\t\t\t\t\theld.bw = 0"
			)
			has("local armCap = math.min(cap, PoseGuard.STEP_MAX * 60 * dt)") -- A-217 item 3 (c), A-229 (a rate)
			has("ReceiveContact.capArms(pose, st.rcApplied or preArms, armCap)")
			has("ReceiveContact.elbowHold(pose),") -- A-217 item 1
			has('"rcK", -- A-217')
			has("st.rcK, st.rcRoot, st.rcApplied = nil, nil, nil")
			has("return letGoHips(pose)")
			has("warnSkew(st, info.skew)")
			has("st.rcHip = nil")
			has('"rcHip", -- T-208 part A step 1')
			-- the rigid solve runs after the body layer and the lean, before the step limit and the apply
			local lean = string.find(
				ba,
				"ReceiveContact.tiltRoll(st.rcN, st.source:rootCFrame(), tiltSd, tiltS, rcP)",
				1,
				true
			) :: number
			local rigidAt = string.find(ba, "ArmReach.rigidReceive(", 1, true) :: number
			local limit = string.find(
				ba,
				"solved[side] = ReceiveContact.limitAngles(prev[side], solved[side], cap)",
				1,
				true
			) :: number
			expect.truthy(
				lean < rigidAt and rigidAt < limit,
				"lean, then the rigid solve, then the step limit"
			)
			-- R-216: a throttled frame with a joined prev skips the rigid search (hips held, arms = prev, no warn)
			local skipHead = "if rcP.Rigid >= 0.5 and skip and prev.Left and prev.Right then"
			local skipAt = string.find(ba, skipHead, 1, true)
			expect.truthy(skipAt ~= nil, "the skip branch")
			local skipEnd = string.find(ba, "elseif rcP.Rigid >= 0.5 then", skipAt, true)
			expect.truthy(
				skipEnd ~= nil and skipEnd < rigidAt,
				"the skip branch comes before the rigid search"
			)
			local skipBody = string.sub(ba, skipAt :: number, skipEnd :: number)
			expect.truthy(
				string.find(skipBody, "rigidReceive", 1, true) == nil,
				"no rigidReceive on a skip frame"
			)
			expect.truthy(string.find(skipBody, "warnSkew", 1, true) == nil, "no warnSkew on a skip frame")
			expect.truthy(
				string.find(
					skipBody,
					"ArmReach.hipsShifted(pose, st.rcHip or Vector3.zero, rigidLegs())",
					1,
					true
				) ~= nil,
				"the skip frame's body = hipsShifted(pose, rcHip)"
			)
			-- R-216: the rigid solve's step limit is one fraction for both arms; the per-hand path keeps limitAngles
			local pairAt =
				string.find(ba, "solved = ReceiveContact.limitPair(prev, rigidSolved, cap)", 1, true)
			expect.truthy(pairAt ~= nil and rigidAt < (pairAt :: number), "limitPair for the rigid solve")
			-- the warning is Studio-only
			local fnAt = string.find(ba, "local function warnSkew(", 1, true) :: number
			local fnEnd = string.find(ba, "\nend\n", fnAt, true) :: number
			expect.truthy(
				string.find(string.sub(ba, fnAt, fnEnd), "if isStudio and skew > ArmReach.SkewWarn", 1, true)
					~= nil,
				"warn-once behind isStudio"
			)
			expect.equal(Config.Anim.ReceiveContact.Rigid, 1, "FLIPPED: default on (A-243)")
			local list = fs.readFile("src/shared/TuneList.luau")
			expect.truthy(string.find(list, '"Anim.ReceiveContact.Rigid"', 1, true) ~= nil, "Rigid listed")
		end)
	end

	-- T-202 part 2d (A-207): the envelope's tc switch eases
	do
		local Q156 = {
			{ "left-low", -2.5, -1.2 },
			{ "centre-waist", 0, 0.2 },
			{ "right-high", 2.5, 1.8 },
			{
				"wide-right-waist",
				3.8,
				0.2,
			},
		}
		local function studioPath(side: number, y: number): Trajectory.Trajectory
			local p0 = ROOT * Vector3.new(side / 2, 5, -18)
			local target = ROOT * Vector3.new(side, y, -1.4)
			return Trajectory.new(p0, (target - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
		end
		type EaseRun = {
			dw: number,
			dbw: number,
			wc: number,
			gate: number,
			tc: number,
			n: number,
			w: { number },
			bw: { number },
		}
		-- frames from T0 to the contact (the first frame at or past the frame's tc); armed from `armAt` (box entry);
		-- the root steps to `root2` at `stepAt`; `untilEnd` runs the whole path (replay)
		local function easeRun(
			p: ReceiveContact.Params,
			traj: Trajectory.Trajectory,
			fps: number,
			armAt: number?,
			root2: CFrame?,
			stepAt: number?,
			untilEnd: boolean?
		): EaseRun
			local dt = 1 / fps
			local st: ReceiveContact.FrameState = {}
			local out: EaseRun =
				{ dw = 0, dbw = 0, wc = -1, gate = -1, tc = math.huge, n = 0, w = {}, bw = {} }
			local pw: number?, pbw: number? = nil, nil
			for i = 0, math.floor(1.3 * fps) do
				local t = T0 + i * dt
				local root = if root2 and stepAt and t >= stepAt then root2 else ROOT
				local entryT = if armAt and t >= armAt
					then ReceiveContact.entryTime(traj, t, root, 1, p.Horizon, p.ScanStep)
					else nil
				local f = ReceiveContact.frame(st, traj, t, dt, root, R, p, entryT)
				table.insert(out.w, if f then f.w else -1)
				table.insert(out.bw, if f then f.bw else -1)
				if f then
					out.n += 1
					if pw and pbw then
						out.dw = math.max(out.dw, math.abs(f.w - pw))
						out.dbw = math.max(out.dbw, math.abs(f.bw - pbw))
					end
					pw, pbw = f.w, f.bw
					if not untilEnd and t >= f.tc - 1e-9 then
						out.wc, out.gate, out.tc = f.w, ReceiveContact.gate(f.miss, p), f.tc
						break
					end
				end
			end
			return out
		end
		-- A fixed ease of `e` s (A-253: TcEaseGain 0, so the ease doesn't grow with the switch); `gain` overrides it
		local function withEase(e: number, gain: number?): ReceiveContact.Params
			local q = table.clone(P) :: any
			q.TcEase = e
			q.TcEaseGain = gain or 0
			return q
		end

		test("row 54 (T-202 part 2d): tcEase tables", function()
			local p = withEase(0.067)
			local e: ReceiveContact.TcEase = {}
			expect.equal(ReceiveContact.tcEase(e, 10.5, 10, p), 10.5, "first frame: raw")
			expect.equal(ReceiveContact.tcEase(e, 10.505, 10.01, p), 10.505, "drift <= TcJump: raw")
			-- arming: the raw tc jumps 0.08 earlier with 0.3 s to go -> eases over TcEase
			local now = 10.02
			expect.near(
				ReceiveContact.tcEase(e, 10.425, now, p),
				10.505,
				1e-9,
				"the switch frame reads the old tc"
			)
			local mid = ReceiveContact.tcEase(e, 10.425, now + 0.067 / 2, p)
			expect.near(mid, 10.465, 1e-9, "half way (smoothstep 0.5)")
			expect.near(
				ReceiveContact.tcEase(e, 10.425, now + 0.067, p),
				10.425,
				1e-9,
				"the new tc after TcEase"
			)
			expect.near(ReceiveContact.tcEase(e, 10.425, now + 0.1, p), 10.425, 1e-9, "done: raw")
			-- the cap: a late switch (0.03 s to go) reaches the new tc by the new tc
			local c: ReceiveContact.TcEase = {}
			ReceiveContact.tcEase(c, 11.1, 10.9, p)
			ReceiveContact.tcEase(c, 11.0, 10.97, p) -- 0.03 s before the new tc
			expect.truthy(
				c.dur ~= nil and math.abs((c.dur :: number) - 0.03) < 1e-9,
				`E = to - now ({c.dur})`
			)
			expect.near(
				ReceiveContact.tcEase(c, 11.0, 11.0, p),
				11.0,
				1e-9,
				"the read is the new tc at the new tc"
			)
			-- to <= now: snap
			local z: ReceiveContact.TcEase = {}
			ReceiveContact.tcEase(z, 11.1, 10.9, p)
			expect.equal(ReceiveContact.tcEase(z, 10.95, 10.95, p), 10.95, "to <= now: snap")
			-- a switch mid-ease starts from the current read; drift mid-ease moves the end
			local m: ReceiveContact.TcEase = {}
			ReceiveContact.tcEase(m, 20.5, 20, p)
			ReceiveContact.tcEase(m, 20.4, 20.01, p)
			local before = ReceiveContact.tcEase(m, 20.4, 20.03, p)
			local onSwitch = ReceiveContact.tcEase(m, 20.6, 20.03, p) -- a re-pick on the same instant
			expect.near(onSwitch, before, 1e-9, "the next ease starts from the current read")
			local d: ReceiveContact.TcEase = {}
			ReceiveContact.tcEase(d, 30.5, 30, p)
			ReceiveContact.tcEase(d, 30.4, 30.01, p)
			ReceiveContact.tcEase(d, 30.405, 30.02, p) -- drift (0.005 <= TcJump)
			expect.near(d.to :: number, 30.405, 1e-12, "drift mid-ease moved the end")
			expect.near(
				ReceiveContact.tcEase(d, 30.405, 30.01 + 0.067, p),
				30.405,
				1e-9,
				"drift moved the end"
			)
			-- bad input clears
			local n: ReceiveContact.TcEase = { last = 1, from = 1, to = 2, at = 0, dur = 1 }
			local nan = ReceiveContact.tcEase(n, 0 / 0, 0.5, p)
			expect.truthy(nan ~= nan and n.last == nil and n.from == nil, "NaN clears")
			-- TcEase 0: every switch snaps
			local o: ReceiveContact.TcEase = {}
			ReceiveContact.tcEase(o, 10.5, 10, withEase(0))
			expect.equal(ReceiveContact.tcEase(o, 10.4, 10.02, withEase(0)), 10.4, "TcEase 0: snap")

			-- R-218 1: a linear drift of 0.02 per frame (above TcJump) is no switch after the first two frames, and the read
			-- is the raw tc once the first frames' ease is done
			local function drift(
				stepAt: number?
			): (number, { boolean }, { number }, { number }, ReceiveContact.TcEase)
				local q: ReceiveContact.TcEase = {}
				local sw, reads, raws = {}, {}, {}
				local firstAt: number? = nil
				for i = 0, 40 do
					local now = 10 + i / 60
					local raw = 10.5 + 0.02 * i - (if stepAt and i >= stepAt then 0.03 else 0)
					local r = ReceiveContact.tcEase(q, raw, now, p, 1 / 60)
					sw[i] = q.skip == true
					reads[i], raws[i] = r, raw
					if i == 1 then
						firstAt = now
					end
				end
				return firstAt :: number, sw, reads, raws, q
			end
			local at1, sw1, reads1, raws1 = drift(nil)
			expect.truthy(sw1[1], "the first-difference test on frame 1 (no slope yet)")
			for i = 2, 40 do
				expect.truthy(not sw1[i], `drift frame {i}: not a switch`)
				if 10 + i / 60 >= at1 + 0.067 then
					expect.near(reads1[i], raws1[i], 1e-9, `drift frame {i}: read = raw`)
				end
			end
			-- the same drift with a -0.03 step on frame 10: one switch, the frame after isn't one, read = raw by at + E
			local _, sw2, reads2, raws2 = drift(10)
			local count = 0
			for i = 2, 40 do
				count += if sw2[i] then 1 else 0
			end
			expect.equal(count, 1, "one switch after the first two frames")
			expect.truthy(sw2[10], "the step on frame 10 is the switch")
			expect.truthy(not sw2[11], "the frame after a switch is not a switch")
			expect.truthy(
				math.abs(reads2[10] - raws2[10]) > 0.005,
				"the step eases (the weights change there)"
			)
			for i = 10, 40 do
				if 10 + i / 60 >= 10 + 10 / 60 + 0.067 - 1e-9 then
					expect.near(reads2[i], raws2[i], 1e-9, `step frame {i}: read = raw by at + E`)
				end
			end
			-- R-218 2: drift earlier mid-ease keeps the cap: at + dur <= to on every frame
			local k: ReceiveContact.TcEase = {}
			local kRaw = { 11.2, 11.2, 11.0133 }
			for i = 3, 12 do
				kRaw[i + 1] = kRaw[i] - 0.005 -- 0.005 earlier a frame (a smooth drift)
			end
			local capped = 0
			for i, raw in kRaw do
				local now = 10.9 + (i - 1) / 60
				local r = ReceiveContact.tcEase(k, raw, now, p, 1 / 60)
				if k.dur ~= nil then
					capped += 1
					expect.truthy(
						(k.at :: number) + (k.dur :: number) <= (k.to :: number) + 1e-9,
						`frame {i}: at + dur {(k.at :: number) + (k.dur :: number)} <= to {k.to}`
					)
				end
				if now >= raw - 1e-9 then
					expect.near(r, raw, 1e-9, `frame {i}: the read is the tc at the tc`)
				end
			end
			expect.truthy(k.skip == false and capped >= 3, `an ease ran over the drift ({capped} frames)`)
			-- A-209: a switch that leaves both weights unchanged snaps; one that changes them eases
			local s0: ReceiveContact.TcEase = {}
			ReceiveContact.tcEase(s0, 20.5, 19.0, p, 1 / 60)
			expect.equal(ReceiveContact.tcEase(s0, 20.4, 19.01, p, 1 / 60), 20.4, "before both ramps: snap")
			expect.truthy(s0.skip == true and s0.from == nil, "a switch, no ease")
			local s1: ReceiveContact.TcEase = {}
			ReceiveContact.tcEase(s1, 20.5, 20.39, p, 1 / 60)
			expect.equal(
				ReceiveContact.tcEase(s1, 20.45, 20.40, p, 1 / 60),
				20.45,
				"on the full plateau: snap"
			)
			expect.truthy(s1.skip == true and s1.from == nil, "a switch, no ease (plateau)")
			local s2: ReceiveContact.TcEase = {}
			ReceiveContact.tcEase(s2, 20.5, 20.25, p, 1 / 60)
			expect.near(ReceiveContact.tcEase(s2, 20.42, 20.26, p, 1 / 60), 20.5, 1e-9, "w changes: ease")
			expect.truthy(s2.from ~= nil, "eases (w changes)")
		end)

		-- A-253 (3): `live` (the twin) also shows the fixed ease (TcEaseGain 0, today's before) breaking the bar on the
		-- T-244 box, where the arming switch is ~4 x the slab's
		test(
			"row 54b (A-253): the ease grows with the switch: max(TcEase, min(TcEaseGain x |dtc|, TcEaseMax)), capped by tc - now",
			function()
				local p = withEase(0.067, 3.5)
				local q = p :: any
				q.TcEaseMax = 0.25
				-- each case: a raw tc settled at `t0` (two frames), then a switch to `t1` at `now`: the ease's duration
				local function durFor(t0: number, t1: number, now: number): number?
					local e: ReceiveContact.TcEase = {}
					ReceiveContact.tcEase(e, t0, now - 2 / 60, p, 1 / 60)
					ReceiveContact.tcEase(e, t0, now - 1 / 60, p, 1 / 60)
					ReceiveContact.tcEase(e, t1, now, p, 1 / 60)
					return e.dur
				end
				-- now 10, the weights ramp there (tc - IkLead .. tc - IkFull), so every switch below eases
				expect.near(
					durFor(10.2, 10.181, 10) :: number,
					0.067,
					1e-9,
					"a slab-sized 0.019 switch keeps TcEase (3.5 x 0.019 < 0.067)"
				)
				expect.near(durFor(10.35, 10.28, 10) :: number, 3.5 * 0.07, 1e-9, "a 0.07 switch eases 0.245")
				expect.near(
					durFor(10.4, 10.3, 10) :: number,
					0.25,
					1e-9,
					"a 0.1 switch is capped at TcEaseMax"
				)
				expect.near(
					durFor(10.2, 10.12, 10) :: number,
					0.12,
					1e-9,
					"the cap tc - now still holds (0.12 < 0.28)"
				)
				-- gain 0 is the fixed ease
				local f = withEase(0.067)
				local e: ReceiveContact.TcEase = {}
				ReceiveContact.tcEase(e, 10.25, 10 - 2 / 60, f, 1 / 60)
				ReceiveContact.tcEase(e, 10.25, 10 - 1 / 60, f, 1 / 60)
				ReceiveContact.tcEase(e, 10.18, 10, f, 1 / 60)
				expect.near(e.dur :: number, 0.067, 1e-9, "gain 0: TcEase")
				-- Config: A-255 (b) flipped it on (3.5 / 0.25) with the Rigid 0 let-go leaks fixed (ReceiveRigidRows 72c)
				expect.equal(P.TcEaseGain, 3.5, "Config TcEaseGain (on, A-255)")
				expect.equal(P.TcEaseMax, 0.25, "Config TcEaseMax")
			end
		)

		local function row55(live: boolean?)
			-- A-255 (b): Config's gain (3.5) on both; the twin asserts the fixed ease (gain 0) still fails on today's box
			do
				local lines = {}
				local bad = {}
				local offBreaks = false
				local fixedBreaks = false
				for _, fps in FPS do
					for _, ball in Q156 do
						local name, side, y = ball[1] :: string, ball[2] :: number, ball[3] :: number
						local traj = studioPath(side, y)
						local entry = ReceiveContact.entryTime(traj, T0, ROOT, 1, 2, P.ScanStep) :: number
						local u = easeRun(P, traj, fps)
						local line = string.format("%3d %-17s unarmed %.3f / %.3f", fps, name, u.dw, u.dbw)
						for _, lead in { 0.17, 0.28 } do
							local a = easeRun(P, traj, fps, entry - lead)
							if not (a.dw <= 1.5 * u.dw + 1e-9) then
								table.insert(bad, `{name} @ {fps} lead {lead}: dw {a.dw} vs {u.dw}`)
							end
							if not (a.dbw <= 1.5 * u.dbw + 1e-9) then
								table.insert(bad, `{name} @ {fps} lead {lead}: dbw {a.dbw} vs {u.dbw}`)
							end
							local off = easeRun(withEase(0), traj, fps, entry - lead)
							if lead == 0.17 and off.dw > 1.5 * u.dw then
								offBreaks = true
							end
							if live then
								local fixed = easeRun(withEase(P.TcEase), traj, fps, entry - lead)
								if fixed.dw > 1.5 * u.dw or fixed.dbw > 1.5 * u.dbw then
									fixedBreaks = true
								end
							end
							line ..= string.format(
								" | %.2f: %.3f / %.3f (off %.3f / %.3f)",
								lead,
								a.dw,
								a.dbw,
								off.dw,
								off.dbw
							)
						end
						table.insert(lines, line)
					end
				end
				print(
					"[row 55] fps ball | unarmed max dw / dbw | lead: armed dw / dbw (TcEase 0)\n"
						.. table.concat(lines, "\n")
				)
				expect.truthy(#bad == 0, `{#bad} over 1.5 x: ` .. table.concat(bad, "; "))
				expect.truthy(
					offBreaks,
					"with TcEase 0 the 0.17 arming breaks the bar (the row sees the pop)"
				)
				if live then
					expect.truthy(
						fixedBreaks,
						"A-253: on the T-244 box the fixed TcEase (gain 0) breaks the bar (the scaled ease is what holds it)"
					)
				end
			end
		end
		test(
			"row 55 (T-202 part 2d): arming at entry - 0.17 / - 0.28 keeps dw, dbw <= 1.5 x the unarmed step",
			row55
		)
		-- T-244 batch report, the live twin: the same balls on today's box. The box entry is 0.050-0.068 s before the closest
		-- approach (0.016-0.019 on the slab), so with the fixed TcEase 0.067 the arming step was ~4 x: 36 of 48 cells over
		-- (left-low @ 30 lead 0.17: dw 0.441 vs the unarmed 0.244). A-253 (3): the ease grows with the switch
		-- (TcEaseGain 3.5 x |dtc|, TcEaseMax 0.25): worst 1.43 x (centre-waist @ 60 lead 0.17: 0.177 vs 0.124); the fixed
		-- ease fails in the same row. A-255 (b): on in Config (the Rigid 0 let-go's HipStep / skate leaks it exposed in
		-- ReceiveRigidRows 68d / 72b are fixed: row 72c).
		test(
			"row 55 (T-202 part 2d): arming at entry - 0.17 / - 0.28 keeps dw, dbw <= 1.5 x the unarmed step (live box)",
			function()
				row55(true)
			end
		)

		test(
			"row 56 (T-202 part 2d): the contact frame at full weight; an entry re-pick by a root step",
			function()
				local lines = {}
				-- flat balls for the re-pick (the Q-156 balls fall at ~43 studs/s, so a root step moves their entry ~0.016 s)
				local sweet = ReceiveContact.sweetSpot(ROOT, P)
				local FLAT = {
					{ "flat-centre", pathThrough(sweet, Vector3.new(-20, -3, 0)) },
					{ "flat-left", pathThrough(sweet + Vector3.new(0, -0.6, -1.5), Vector3.new(-20, -3, 2)) },
					{ "flat-right", pathThrough(sweet + Vector3.new(0, 0.6, 1.5), Vector3.new(-20, -3, -2)) },
				}
				for _, fps in FPS do
					local dt = 1 / fps
					for _, ball in Q156 do
						local name, side, y = ball[1] :: string, ball[2] :: number, ball[3] :: number
						local traj = studioPath(side, y)
						local entry = ReceiveContact.entryTime(traj, T0, ROOT, 1, 2, P.ScanStep) :: number
						for _, lead in { 0.03, dt } do
							local a = easeRun(P, traj, fps, entry - lead)
							expect.truthy(
								a.gate > 0 and math.abs(a.wc - a.gate) <= 1e-9,
								`{name} @ {fps} late arm {lead}: w {a.wc} gate {a.gate}`
							)
						end
					end
					for _, ball in FLAT do
						local name, traj = ball[1] :: string, ball[2] :: Trajectory.Trajectory
						local entry = ReceiveContact.entryTime(traj, T0, ROOT, 1, 2, P.ScanStep) :: number
						local u = easeRun(P, traj, fps)
						-- readout (Q-158, not asserted): arming on a flat ball moves tc further than the Q-156 balls do
						local close = (ReceiveContact.predict(traj, T0, sweet, P) :: any).tc
						for _, lead in { 0.17, 0.28 } do
							local on = easeRun(P, traj, fps, entry - lead)
							local off = easeRun(withEase(0), traj, fps, entry - lead)
							expect.truthy(
								on.gate > 0 and math.abs(on.wc - on.gate) <= 1e-9,
								`{name} @ {fps} arm {lead}: contact w {on.wc} gate {on.gate}`
							)
							if lead == 0.17 then
								-- A-209: a readout against 1.5 x; eased <= no ease is asserted. The 0.28 arming lands 0.02 s
								-- inside the new tc's ikWeight ramp (IkLead 0.3), so w changes and A-209's snap can't fire:
								-- printed only (Q-160)
								expect.truthy(
									on.dw <= off.dw + 1e-9 and on.dbw <= off.dbw + 1e-9,
									`{name} @ {fps} arm 0.17: eased {on.dw} / {on.dbw} <= no ease {off.dw} / {off.dbw}`
								)
							end
							table.insert(
								lines,
								string.format(
									"%3d %-11s arm %.2f (tc %+.3f s): dw %.3f (off %.3f, unarmed %.3f), dbw %.3f (off %.3f, unarmed %.3f)",
									fps,
									name,
									lead,
									entry - close,
									on.dw,
									off.dw,
									u.dw,
									on.dbw,
									off.dbw,
									u.dbw
								)
							)
						end
						-- per direction, the smallest step (1.0 / 1.5 / 2.0 studs) that moves this ball's entry >= 0.05 s
						local steps = {}
						for _, sign in { 1, -1 } do
							for _, mag in { 1.0, 1.5, 2.0 } do
								local e2 = ReceiveContact.entryTime(
									traj,
									T0,
									ROOT * CFrame.new(0, 0, sign * mag),
									1,
									2,
									P.ScanStep
								)
								if e2 and math.abs(e2 - entry) >= 0.05 then
									table.insert(steps, sign * mag)
									break
								end
							end
						end
						expect.equal(#steps, 2, `{name}: a step each way moves the entry >= 0.05 s`)
						for _, back in steps do
							-- a step back moves the entry later (A-207's 1.5 x bar); a step forward earlier: w has less time left to climb
							-- the ramp, which no ease ending by the new tc can spread to 1.5 x (Q-158): eased <= no ease, printed
							local strict = back > 0
							local root2 = ROOT * CFrame.new(0, 0, back) -- +Z = a step back from the ball
							local entry2 =
								ReceiveContact.entryTime(traj, T0, root2, 1, 2, P.ScanStep) :: number
							expect.truthy(
								math.abs(entry2 - entry) >= 0.05,
								`{name}: the step moves the entry >= 0.05 s ({entry2 - entry})`
							)
							-- mid-approach: armed from the start (only the re-pick switches tc), the step at the earlier entry - 0.15
							local stepAt = math.min(entry, entry2) - 0.15
							local a = easeRun(P, traj, fps, T0, root2, stepAt)
							expect.truthy(
								not strict or a.dw <= 1.5 * u.dw + 1e-9,
								`{name} @ {fps} step {back}: dw {a.dw} vs {u.dw}`
							)
							expect.truthy(
								not strict or a.dbw <= 1.5 * u.dbw + 1e-9,
								`{name} @ {fps} step {back}: dbw {a.dbw} vs {u.dbw}`
							)
							expect.truthy(
								a.gate > 0 and math.abs(a.wc - a.gate) <= 1e-9,
								`{name} @ {fps} step {back}: contact w {a.wc}`
							)
							local off = easeRun(withEase(0), traj, fps, T0, root2, stepAt)
							expect.truthy(
								strict or a.dw <= off.dw + 1e-9,
								`{name} @ {fps} step {back}: eased {a.dw} <= no ease {off.dw}`
							)
							table.insert(
								lines,
								string.format(
									"%3d %-11s step %+.1f: entry %+.3f s, dw %.3f (off %.3f, unarmed %.3f), dbw %.3f (off %.3f, unarmed %.3f)",
									fps,
									name,
									back,
									entry2 - entry,
									a.dw,
									off.dw,
									u.dw,
									a.dbw,
									off.dbw,
									u.dbw
								)
							)
							if back > 0 then
								-- a late re-pick later: the step 0.03 s before the new entry; the contact frame at full weight
								local late = easeRun(P, traj, fps, T0, root2, entry2 - 0.03)
								expect.truthy(
									late.gate > 0 and math.abs(late.wc - late.gate) <= 1e-9,
									`{name} @ {fps} late re-pick: w {late.wc} gate {late.gate}`
								)
							end
						end
					end
				end
				print(
					"[row 56] fps ball step: entry shift, dw, dbw"
						.. string.char(10)
						.. table.concat(lines, string.char(10))
				)
			end
		)

		test("row 57 (T-202 part 2d): replay / remote frames unchanged; the wiring", function()
			for _, fps in FPS do
				for _, ball in STUDIO_BALLS do
					local name, side, y = ball[1] :: string, ball[2] :: number, ball[3] :: number
					local traj = studioPath(side, y)
					local on = easeRun(P, traj, fps, nil, nil, nil, true)
					local off = easeRun(withEase(0), traj, fps, nil, nil, nil, true)
					expect.truthy(on.n > 0, `{name} @ {fps}: reached for`)
					for i, w in on.w do
						if w ~= off.w[i] or on.bw[i] ~= off.bw[i] then
							error(`{name} @ {fps} frame {i}: {w} / {on.bw[i]} vs {off.w[i]} / {off.bw[i]}`)
						end
					end
				end
			end
			local rc = fs.readFile("src/shared/ReceiveContact.luau")
			local function has(needle: string)
				expect.truthy(string.find(rc, needle, 1, true) ~= nil, needle)
			end
			has("local tcRead = ReceiveContact.tcEase(ease :: TcEase, tc, t, p, dt)")
			has("local w = ReceiveContact.ikWeight(t, tcRead, dt, p) * gate")
			has("local bw = ReceiveContact.bodyWeight(t, tcRead, dt, p) * gate")
			has("state.ease = nil")
			local _, count = string.gsub(rc, "tcRead", "")
			expect.equal(
				count,
				6,
				"tcRead read only by the two weights (+ its definition, the type and the out field)"
			)
			expect.equal(P.TcEase, 0.067, "TcEase (A-204's number)")
			expect.equal(P.TcJump, 0.01, "TcJump")
			local list = fs.readFile("src/shared/TuneList.luau")
			expect.truthy(string.find(list, '"Anim.ReceiveContact.TcEase"', 1, true) ~= nil, "TcEase listed")
			expect.truthy(string.find(list, '"Anim.ReceiveContact.TcJump"', 1, true) ~= nil, "TcJump listed")
		end)

		test(
			"row 58 (R-218): a moving root, unarmed: the weights follow the raw tc at 30 / 60 / 144 (one ease at most)",
			function()
				local sweet = ReceiveContact.sweetSpot(ROOT, P)
				local balls: { { any } } = {
					{ "flat-centre", pathThrough(sweet, Vector3.new(-20, -3, 0)) },
					{ "flat-left", pathThrough(sweet + Vector3.new(0, -0.6, -1.5), Vector3.new(-20, -3, 2)) },
					{ "flat-right", pathThrough(sweet + Vector3.new(0, 0.6, 1.5), Vector3.new(-20, -3, -2)) },
				}
				for _, ball in STUDIO_BALLS do
					table.insert(balls, { ball[1], studioPath(ball[2] :: number, ball[3] :: number) })
				end
				local SPEEDS = { 9.6, 16, 24.4 } -- stance (WalkSpeed x BumpStanceSpeedMultiplier), walk, sprint
				local MOVE = 0.15 -- s after T0 the root starts moving (mid-approach)
				local lines = {}
				for _, fps in FPS do
					local dt = 1 / fps
					local worstW, worstB, maxSw, contacts, runs = 0, 0, 0, 0, 0
					for _, ball in balls do
						local name, traj = ball[1] :: string, ball[2] :: Trajectory.Trajectory
						local v = Trajectory.velocityAt(traj, T0)
						local along = Vector3.new(v.X, 0, v.Z).Unit -- the ball's horizontal line
						for _, speed in SPEEDS do
							for _, sign in { 1, -1 } do -- 1: toward the ball (against its travel), -1: away
								runs += 1
								local vel = along * (-sign * speed)
								local st: ReceiveContact.FrameState = {}
								local sw = 0
								for i = 0, math.floor(1.3 * fps) do
									local t = T0 + i * dt
									local root = ROOT + vel * math.max(t - (T0 + MOVE), 0)
									local f = ReceiveContact.frame(st, traj, t, dt, root, R, P, nil)
									if f then
										local e = st.ease
										if e and e.skip then
											sw += 1
										end
										local gate = ReceiveContact.gate(f.miss, P)
										local dw =
											math.abs(f.w - ReceiveContact.ikWeight(t, f.tc, dt, P) * gate)
										local dbw =
											math.abs(f.bw - ReceiveContact.bodyWeight(t, f.tc, dt, P) * gate)
										if t >= T0 + MOVE + 0.1 - 1e-9 then
											worstW, worstB = math.max(worstW, dw), math.max(worstB, dbw)
											if dw > 0.02 or dbw > 0.02 then
												error(
													`{name} @ {fps} speed {sign * speed} t {t - T0}: |dw| {dw}, |dbw| {dbw} (tc {f.tc}, read {f.tcRead})`
												)
											end
										end
										if t >= f.tc - 1e-9 then
											contacts += 1
											expect.truthy(
												gate > 0 and math.abs(f.w - gate) <= 1e-9,
												`{name} @ {fps} speed {sign * speed}: contact w {f.w} gate {gate}`
											)
											break
										end
									end
								end
								maxSw = math.max(maxSw, sw)
							end
						end
					end
					table.insert(
						lines,
						string.format(
							"%3d fps: %d runs (%d reach the contact), switches per approach <= %d, worst |w - w(raw)| %.4f, |bw - bw(raw)| %.4f",
							fps,
							runs,
							contacts,
							maxSw,
							worstW,
							worstB
						)
					)
				end
				print("[R-218] row 58:\n" .. table.concat(lines, "\n"))
			end
		)
	end

	-- T-208 part A step 2 slice 1 (Coder A): the step-shuffle wired (frame latches the plan behind Rigid, the budget is
	-- what's left after the travel, footLayer draws the feet before the body layer, the step back inside CatchUp)
	do
		local P1: ReceiveContact.Params = table.clone(P)
		P1.Rigid = 1
		local function ankles(q: PoseMath.Pose): any
			return PoseMath.anklePoints(q, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
		end
		local function ballTraj(side: number, y: number): Trajectory.Trajectory
			local p0 = ROOT * Vector3.new(side / 2, 5, -18)
			local aim = ROOT * Vector3.new(side, y, -1.4)
			return Trajectory.new(p0, (aim - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
		end

		test(
			"row 59 (T-208 part A step 2): frame latches the footwork behind Rigid; the budget after the travel",
			function()
				local sweet = ReceiveContact.sweetSpot(ROOT, P)
				local kinds: { [string]: number } = {}
				for _, side in { -5.0, -4.5, -3.8, -2.5, -0.5, 0, 0.5, 2.5, 3.8, 4.5, 5.0 } do
					local traj = ballTraj(side, 0.2)
					local st0: ReceiveContact.FrameState, st1: ReceiveContact.FrameState = {}, {}
					local fw0: ReceiveContact.Footwork? = nil
					for i = 0, 40 do
						local t = T0 + i / 60
						local f0 = ReceiveContact.frame(st0, traj, t, 1 / 60, ROOT, R, P)
						local f1 = ReceiveContact.frame(st1, traj, t, 1 / 60, ROOT, R, P1)
						if f0 and f1 then
							expect.truthy(f0.fw == nil and st0.fw == nil, `{side}: Rigid 0 plans no footwork`)
							local d = ROOT:VectorToObjectSpace(f1.pc - sweet)
							expect.near(
								f0.b.lunge.X,
								ReceiveContact.budget(d, P).lunge.X,
								1e-9,
								`{side}: Rigid 0 budget = d's`
							)
							local fw = f1.fw :: ReceiveContact.Footwork
							expect.truthy(fw ~= nil, `{side}: Rigid 1 plans`)
							if fw0 == nil then
								fw0 = fw
								expect.equal(f1.fwT0, t, `{side}: plan time 0 = its first frame`)
								local want = ReceiveContact.footwork(d.X, f1.tc - t, P1)
								expect.equal(fw.kind, want.kind, `{side}: the plan = footwork(d, lead)`)
								expect.near(fw.travel, want.travel, 1e-9, `{side}: travel`)
								kinds[fw.kind] = (kinds[fw.kind] or 0) + 1
								-- A-216 item 2: a one-step ball with the lead is one step-close pair
								if math.abs(d.X) <= P1.OneStep and fw.kind == "Shuffle" then
									expect.equal(fw.pairs, 1, `{side}: a one-step ball takes one pair`)
									kinds.OnePair = (kinds.OnePair or 0) + 1
								end
							else
								expect.truthy(fw == fw0, `{side}: latched (the same plan every frame)`)
							end
							local b = ReceiveContact.budget(d - Vector3.new(fw.travel, 0, 0), P1)
							for _, k in { "lunge", "hips", "spine", "arms", "slide", "cheat" } do
								expect.truthy(
									(((f1.b :: any)[k] :: Vector3) - ((b :: any)[k] :: Vector3)).Magnitude
										<= 1e-9,
									`{side}: budget {k} = budget(d - travel)`
								)
							end
							if fw.kind == "Shuffle" then
								expect.truthy(
									math.abs(f1.b.lunge.X) <= math.abs(f0.b.lunge.X) + 1e-9,
									`{side}: the travel leaves the lunge less`
								)
							end
						end
					end
					-- the contact gone: the plan is cleared with the state
					ReceiveContact.frame(st1, traj, T0 + 5, 1 / 60, ROOT, R, P1)
					expect.truthy(st1.fw == nil and st1.fwT0 == nil, `{side}: cleared with the contact`)
				end
				expect.truthy((kinds.Shuffle or 0) >= 4, "the wide balls shuffle")
				-- OneStepClose 0 (A-216 item 2 built at 0, Q-176): the +-2.5 balls step (with 1 they step-close: row 46b)
				expect.truthy((kinds.Step or 0) >= 2 and (kinds.None or 0) >= 3, "the near ones step / don't")
				print(
					string.format(
						"[T-208 A2] row 59: plans None %d, Step %d, Shuffle %d (one pair, A-216: %d)",
						kinds.None or 0,
						kinds.Step or 0,
						kinds.Shuffle or 0,
						kinds.OnePair or 0
					)
				)
			end
		)

		test(
			"row 60 (T-208 part A step 2, A-212): backStep fits CatchUp unless HipSpeed needs longer; backFrom waits for the last step",
			function()
				-- A-212: every shuffle's back steps = min(stepTime, max(CatchUp / #back, 0.75 stride / HipSpeed))
				for _, d in { 3.5, -4.0, 4.5, -5.5 } do
					local f = ReceiveContact.footwork(d, 1.2, P)
					expect.equal(f.kind, "Shuffle", `{d}: a shuffle`)
					expect.equal(#f.back, #f.steps, `{d}: the step back mirrors the steps`)
					local bs = ReceiveContact.backStep(f, P)
					expect.near(
						bs,
						math.min(f.stepTime, math.max(P.CatchUp / #f.back, 0.75 * f.stride / P.HipSpeed)),
						1e-12,
						`{d}: min(stepTime, max(CatchUp / #back, 0.75 stride / HipSpeed))`
					)
					expect.truthy(
						0.75 * f.stride / bs <= P.HipSpeed + 1e-9,
						`{d}: the hips' peak <= HipSpeed`
					)
				end
				-- a quick hips' cap (HipSpeed 30): CatchUp binds
				local fast = table.clone(P)
				fast.HipSpeed = 30
				local short = ReceiveContact.footwork(3.5, 1.2, fast)
				local bs0 = ReceiveContact.backStep(short, fast)
				expect.truthy(
					#short.back * bs0 <= fast.CatchUp + 1e-9,
					`the back steps fit CatchUp ({#short.back * bs0})`
				)
				expect.near(
					bs0,
					math.min(short.stepTime, fast.CatchUp / #short.back),
					1e-12,
					"CatchUp / #back"
				)
				-- the full Travel (two pairs of 1.5): HipSpeed binds over CatchUp (A-212 item 3)
				local fw = ReceiveContact.footwork(4.5, 1.2, P)
				expect.equal(fw.pairs, 2, "Travel 3.0 = two step-close pairs")
				local bs = ReceiveContact.backStep(fw, P)
				expect.near(bs, 0.75 * fw.stride / P.HipSpeed, 1e-12, "HipSpeed wins")
				local q = table.clone(P)
				q.CatchUp = 1.0
				expect.near(
					ReceiveContact.backStep(fw, q),
					fw.stepTime,
					1e-12,
					"a roomy CatchUp keeps the shuffle's step"
				)
				-- A-212 item 2: no time for the pairs at HipSpeed -> fewer pairs, less travel (the budget keeps the rest)
				local slow = table.clone(P)
				slow.HipSpeed = 8
				local cut = ReceiveContact.footwork(4.5, P.ShuffleTime, slow)
				expect.equal(cut.pairs, 1, "one pair fits")
				expect.truthy(math.abs(cut.travel) < 3 - 0.1, `less travel ({cut.travel})`)
				expect.truthy(
					0.75 * cut.stride / cut.stepTime <= slow.HipSpeed + 1e-9,
					"the pair fits HipSpeed"
				)
				expect.near(
					cut.travel,
					cut.steps[1].dx + cut.steps[3].dx,
					1e-9,
					"the ball-side foot ends travel out"
				)
				local last = fw.steps[#fw.steps].t1
				expect.near(
					ReceiveContact.backFrom(fw, 0.1),
					last,
					1e-12,
					"a hold ending mid-shuffle waits for the last step"
				)
				expect.near(
					ReceiveContact.backFrom(fw, last + 0.2),
					last + 0.2,
					1e-12,
					"a later hold end stands"
				)
				expect.near(ReceiveContact.backFrom(fw, 0 / 0), last, 1e-12, "NaN -> the last step")
				-- the back steps with the capped time: one foot in the air at a time, home at backAt + #back bs
				local backAt = last + 0.2
				expect.equal(fw.back[1].foot, "Left", "the far foot leads home")
				for i = 0, 200 do
					local t = backAt + i * (#fw.back * bs) / 200
					local a = ReceiveContact.footworkAt(fw, t, backAt, bs)
					expect.truthy(
						not (a.lift.Left > 0 and a.lift.Right > 0),
						`back t {t}: one foot in the air`
					)
				end
				local home = ReceiveContact.footworkAt(fw, backAt + #fw.back * bs, backAt, bs)
				expect.truthy(
					math.abs(home.feet.Left) <= 1e-9 and math.abs(home.feet.Right) <= 1e-9,
					"home at backAt + #back x backStep"
				)
			end
		)

		test(
			"row 61 (T-208 part A step 2): footLayer frame by frame at 30 / 60 / 144: the hips are the feet's mean "
				.. "<= HipSpeed, home after the step back",
			function()
				local base = ankles(STANCE)
				local off0 = ((STANCE.Root or {}) :: PoseMath.JointPose).offset or Vector3.zero
				-- an empty plan: the pose itself
				local none = ReceiveContact.footworkAt(ReceiveContact.footwork(0.5, 1, P), 0.3)
				local same, b0 = ReceiveContact.footLayer(STANCE, none, LEGS, base, P)
				expect.truthy(same == STANCE and b0 == base, "no step: pose and base unchanged")
				local lines = {}
				for _, fps in FPS do
					local dt = 1 / fps
					local worstLand, worstSkate, worstRate, worstHome = 0, 0, 0, 0
					for _, d in { -5.5, -4.5, -3.5, 3.5, 4.5, 5.5 } do
						for _, lead in { 0.8, 1.2 } do
							local fw = ReceiveContact.footwork(d, lead, P)
							expect.equal(fw.kind, "Shuffle", `{d} {lead}: a shuffle`)
							local backAt = ReceiveContact.backFrom(fw, lead + P.IkRelease)
							local bs = ReceiveContact.backStep(fw, P)
							local lastA: any = nil
							local lastPlanted: { [string]: boolean } = {}
							local lastX: number? = nil
							local n = math.ceil((backAt + #fw.back * bs) * fps) + 1
							for i = 0, n do
								local t = i * dt
								local at = ReceiveContact.footworkAt(fw, t, backAt, bs)
								local out, planted = ReceiveContact.footLayer(STANCE, at, LEGS, base, P)
								local a = ankles(out)
								for _, side in { "Left", "Right" } do
									local miss = ((a[side] :: Vector3) - ((planted :: any)[side] :: Vector3)).Magnitude
									worstLand = math.max(worstLand, miss)
									local isPlanted = at.lift[side] <= 0
									if lastA and isPlanted and lastPlanted[side] then
										worstSkate = math.max(
											worstSkate,
											((a[side] :: Vector3) - lastA[side]).Magnitude
										)
									end
									lastPlanted[side] = isPlanted
								end
								lastA = a
								local x = ((out.Root or {}) :: PoseMath.JointPose).offset or Vector3.zero
								expect.near(
									x.X - off0.X,
									at.hips,
									1e-5,
									`{d} {lead} t {t}: hips = the feet's mean`
								)
								if lastX then
									worstRate = math.max(worstRate, math.abs(x.X - lastX) / dt)
								end
								lastX = x.X
								if i == n then
									worstHome = math.max(worstHome, math.abs(x.X - off0.X))
									for _, side in { "Left", "Right" } do
										worstHome =
											math.max(worstHome, ((a[side] :: Vector3) - base[side]).Magnitude)
									end
								end
							end
						end
					end
					table.insert(
						lines,
						string.format(
							"%d fps: ankles vs plan %.4f, planted skate %.4f (row 61b), hips %.2f studs/s, home %.4f",
							fps,
							worstLand,
							worstSkate,
							worstRate,
							worstHome
						)
					)
					-- the landing and the skate are asserted in row 61b (A-212): printed here
					expect.truthy(worstRate <= P.HipSpeed + 1e-6, `{fps} fps: hips <= HipSpeed ({worstRate})`)
					expect.truthy(worstHome <= 1e-4, `{fps} fps: home after the step back ({worstHome})`)
				end
				print("[T-208 A2] row 61: " .. table.concat(lines, "; "))
			end
		)

		-- A-212: the step-close plan from the Stance: stanceOf measures it, NominalStance (frame's default) equals it
		test(
			"row 63 (A-212): stanceOf(Stance) = NominalStance; wide / narrow from StepFlat and the hips",
			function()
				local s = ReceiveContact.stanceOf(STANCE, LEGS, P)
				local n = ReceiveContact.NominalStance
				for _, k in { "width", "narrow", "wide" } do
					expect.near((s :: any)[k], (n :: any)[k], 0.005, `{k}: measured {(s :: any)[k]}`)
				end
				expect.near(s.narrow, 2 * LEGS.hipHalfWidth, 1e-12, "narrow = the hips' width")
				expect.truthy(s.wide > s.width and s.width > s.narrow, "narrow < stance < wide")
				local q = table.clone(P)
				q.StepFlat = 0.5 -- a foot already past StepFlat: no room, the stance is the widest
				expect.near(
					ReceiveContact.stanceOf(STANCE, LEGS, q).wide,
					s.width,
					1e-12,
					"no room -> wide = stance"
				)
				-- the plan from a given stance: pairs by (wide - narrow), the close never under narrow
				local tight = { width = 1.6, narrow = 1.0, wide = 2.0 }
				local f = ReceiveContact.footwork(4.5, 1.2, P, tight)
				expect.equal(f.pairs, 3, "room 1.0: three pairs for 3.0")
				expect.truthy(
					f.close >= tight.narrow - 1e-9 and f.wide <= tight.wide + 1e-9,
					"inside the stance's room"
				)
				print(
					string.format(
						"[A-212] row 63: Stance width %.4f, narrow %.4f, wide %.4f; Travel 3.0 -> %d pairs, wide %.3f close %.3f",
						s.width,
						s.narrow,
						s.wide,
						ReceiveContact.footwork(4.5, 1.2, P).pairs,
						ReceiveContact.footwork(4.5, 1.2, P).wide,
						ReceiveContact.footwork(4.5, 1.2, P).close
					)
				)
			end
		)

		-- T-208 item 2 ("tilt, no twist"): with Rigid on the trunk tilts the platform toward the pass, ball-side shoulder up
		test(
			"row 64 (T-208 item 2): the tilt puts the ball-side shoulder up on every side ball (FK), yaw 0, <= TiltMax, "
				.. "<= 12 deg a frame; Rigid strips the zone keys' roll; clamps / nil / NaN",
			function()
				local function shoulderDiff(
					q: PoseMath.Pose
				): number -- left shoulder Y - right shoulder Y (FK)
					local t = ArmReach.torsoFrame(ROOT, q, RIG)
					return ArmReach.shoulderPos("Left", t, RIG, q).Y
						- ArmReach.shoulderPos("Right", t, RIG, q).Y
				end
				-- the sign by FK: + Waist roll drops the left shoulder (the zone keys' roll 30 on a left ball = ball-side down)
				expect.truthy(
					shoulderDiff(ReceiveContact.applyTilt(STANCE, 10, 1)) < shoulderDiff(STANCE) - 0.1,
					"+ roll drops the left shoulder"
				)
				-- zoneDelta: Rigid 1 has no Waist roll in any zone, pitch kept; Rigid 0 keeps the keys' roll
				local zl = ReceiveContact.zoneWeights(-1, P.WaistY, P)
				local d0 = ReceiveContact.zoneDelta(zl, P)
				local d1 = ReceiveContact.zoneDelta(zl, P1)
				expect.truthy(((d0.Waist or {}) :: any).roll > 1, "Rigid 0: the keys' roll (ball-side down)")
				expect.truthy(((d1.Waist or {}) :: any).roll == nil, "Rigid 1: no keys' roll")
				local zlow = ReceiveContact.zoneWeights(-1, P.LowY, P)
				expect.near(
					((ReceiveContact.zoneDelta(zlow, P1).Waist or {}) :: any).pitch,
					((ReceiveContact.zoneDelta(zlow, P).Waist or {}) :: any).pitch,
					1e-12,
					"Rigid 1 keeps the keys' Waist pitch"
				)
				-- the helper: clamps, nil, NaN, mirror, yaw untouched, w 0
				local cap = P1.TiltMax
				expect.near(
					ReceiveContact.tilt(ROOT.RightVector, ROOT, P1),
					-cap,
					1e-9,
					"flat right -> -TiltMax"
				)
				expect.near(
					ReceiveContact.tilt(-ROOT.RightVector, ROOT, P1),
					cap,
					1e-9,
					"flat left -> +TiltMax"
				)
				expect.equal(ReceiveContact.tilt(nil, ROOT, P1), 0, "nil n")
				expect.equal(ReceiveContact.tilt(Vector3.new(0 / 0, 1, 0), ROOT, P1), 0, "NaN n")
				expect.equal(ReceiveContact.tilt(ROOT.UpVector, ROOT, P1), 0, "straight up -> 0")
				local nr = (ROOT.UpVector * 2 + ROOT.RightVector * 0.5 - ROOT.LookVector).Unit
				local nl = (ROOT.UpVector * 2 - ROOT.RightVector * 0.5 - ROOT.LookVector).Unit
				expect.near(
					ReceiveContact.tilt(nr, ROOT, P1),
					-math.deg(math.atan2(0.5, 2)),
					1e-6,
					"phi = atan2(x, y)"
				)
				expect.near(
					ReceiveContact.tilt(nl, ROOT, P1),
					-ReceiveContact.tilt(nr, ROOT, P1),
					1e-9,
					"mirror"
				)
				expect.truthy(ReceiveContact.applyTilt(STANCE, 15, 0) == STANCE, "w 0 -> the pose itself")
				expect.truthy(
					ReceiveContact.applyTilt(STANCE, 15, 0 / 0) == STANCE,
					"NaN w -> the pose itself"
				)
				local tq = ReceiveContact.applyTilt(STANCE, 15, 0.5)
				expect.near(
					(tq.Waist :: any).roll,
					(((STANCE.Waist or {}) :: any).roll or 0) + 7.5,
					1e-9,
					"roll x w on top"
				)
				expect.equal((tq.Waist :: any).yaw, ((STANCE.Waist or {}) :: any).yaw, "chest yaw unchanged")
				-- the balls, frame by frame through frame + body (P1) + the tilt: ball-side shoulder up from w >= 0.5
				-- (the platform's face toward the pass), the roll's step <= 12 deg a frame, |roll| <= TiltMax
				local balls = table.clone(STUDIO_BALLS)
				table.insert(balls, { "wide-right-4.5", 4.5, 0.2 })
				table.insert(balls, { "wide-left-5.0", -5.0, 0.2 })
				table.insert(balls, { "wide-right-5.5", 5.5, 0.2 })
				local lines = {}
				for _, fps in FPS do
					local dt = 1 / fps
					local worstStep, worstSign, parts = 0, math.huge, {}
					for _, ball in balls do
						local side = ball[2] :: number
						local traj = ballTraj(side, ball[3] :: number)
						local st: ReceiveContact.FrameState = {}
						local st0: ReceiveContact.FrameState = {}
						local prev: ReceiveContact.BodyPrev? = nil
						local prev0: ReceiveContact.BodyPrev? = nil
						local lastRoll: number? = nil
						local atC, atC0, rollC, best = 0, 0, 0, math.huge
						for i = 0, math.floor(1.1 * fps) do
							local t = T0 + i * dt
							local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, P1)
							local f0 = ReceiveContact.frame(st0, traj, t, dt, ROOT, R, P)
							if f then
								local roll = ReceiveContact.tilt(f.n, ROOT, P1) * math.clamp(f.w, 0, 1)
								expect.truthy(math.abs(roll) <= P1.TiltMax + 1e-9, `{ball[1]}: <= TiltMax`)
								if lastRoll then
									worstStep = math.max(worstStep, math.abs(roll - lastRoll))
								end
								lastRoll = roll
								local layered, info = ReceiveContact.body(
									STANCE,
									f.b,
									f.zones,
									f.bw,
									LEGS,
									nil,
									P1,
									prev,
									dt,
									f.gate
								)
								prev = if info
									then { shift = info.shift, want = info.want, pose = info.pose, w = info.w }
									else nil
								local q =
									ReceiveContact.applyTilt(layered, ReceiveContact.tilt(f.n, ROOT, P1), f.w)
								local up = shoulderDiff(q) * -math.sign(side) -- + = the ball-side shoulder higher
								if math.abs(side) >= 1 and f.w >= 0.5 then
									worstSign = math.min(worstSign, up)
								end
								if math.abs(t - f.tc) < best then
									best, atC, rollC = math.abs(t - f.tc), up, roll
								end
							end
							if f0 then
								local l0, i0 = ReceiveContact.body(
									STANCE,
									f0.b,
									f0.zones,
									f0.bw,
									LEGS,
									nil,
									P,
									prev0,
									dt,
									f0.gate
								)
								prev0 = if i0
									then { shift = i0.shift, want = i0.want, pose = i0.pose }
									else nil
								if f and math.abs(t - f.tc) < 0.5 * dt + 1e-9 then
									atC0 = shoulderDiff(l0) * -math.sign(side)
								end
							end
						end
						if fps == 60 then
							table.insert(
								parts,
								string.format("%s roll %.1f up %.2f (keys %.2f)", ball[1], rollC, atC, atC0)
							)
						end
					end
					expect.truthy(
						worstStep <= 12,
						`{fps} fps: the tilt's step <= 12 deg a frame ({worstStep})`
					)
					expect.truthy(
						worstSign > 0,
						`{fps} fps: the ball-side shoulder up on every side ball ({worstSign})`
					)
					table.insert(
						lines,
						string.format(
							"%d fps: worst step %.2f deg, worst ball-side rise %.3f",
							fps,
							worstStep,
							worstSign
						)
					)
					if #parts > 0 then
						table.insert(
							lines,
							"  60 fps at contact (+ = ball-side up; keys = Rigid 0's zone roll): "
								.. table.concat(parts, ", ")
						)
					end
				end
				print("[T-208 item 2] row 64:\n" .. table.concat(lines, "\n"))
				-- the wiring
				local ba = fs.readFile("src/client/Controllers/BodyAnimator.luau")
				for _, needle in
					{
						"ReceiveContact.tiltRoll(st.rcN, st.source:rootCFrame(), tiltSd, tiltS, rcP)",
						"st.rcN = f.n",
						'"rcN", --',
					}
				do
					expect.truthy(string.find(ba, needle, 1, true) ~= nil, `BodyAnimator has {needle}`)
				end
				local list = fs.readFile("src/shared/TuneList.luau")
				expect.truthy(
					string.find(list, '"Anim.ReceiveContact.TiltMax"', 1, true) ~= nil,
					"TiltMax listed"
				)
			end
		)

		-- A-214 item 1: the visible ball-side-up tilt (TiltSide x the side share, gated by the phase), frame by frame through
		-- frame -> footLayer -> body -> the tilt at 30 / 60 / 144 on row 62's 13 balls
		test(
			"row 64b (A-214 item 1): TiltSide puts the ball-side shoulder up by >= 80 % of the command at contact, "
				.. "level (<= 0.03) while a foot is in the air, <= 12 deg a frame, mirrored; phase / side / roll helpers",
			function()
				local function shoulderDiff(q: PoseMath.Pose): number
					local t = ArmReach.torsoFrame(ROOT, q, RIG)
					return ArmReach.shoulderPos("Left", t, RIG, q).Y
						- ArmReach.shoulderPos("Right", t, RIG, q).Y
				end
				local function spacing(q: PoseMath.Pose): number
					local t = ArmReach.torsoFrame(ROOT, q, RIG)
					return (
						ArmReach.shoulderPos("Left", t, RIG, q) - ArmReach.shoulderPos("Right", t, RIG, q)
					).Magnitude
				end
				local Pt: ReceiveContact.Params = table.clone(P1)
				expect.near(Config.Anim.ReceiveContact.TiltSide, 12, 1e-12, "TiltSide 12 (A-214)")
				expect.near(Config.Anim.ReceiveContact.TiltIn, 0.15, 1e-12, "TiltIn 0.15 (A-214)")
				-- the helpers
				local nr = (ROOT.UpVector * 2 + ROOT.RightVector * 0.5 - ROOT.LookVector).Unit
				local nl = (ROOT.UpVector * 2 - ROOT.RightVector * 0.5 - ROOT.LookVector).Unit
				expect.near(
					ReceiveContact.tiltRoll(nr, ROOT, 0.8, 1, Pt),
					-ReceiveContact.tiltRoll(nl, ROOT, -0.8, 1, Pt),
					1e-9,
					"the roll mirrors left / right"
				)
				expect.near(
					ReceiveContact.tiltRoll(ROOT.UpVector, ROOT, 1, 1, Pt),
					Pt.TiltSide,
					1e-9,
					"a right ball (side +1): + roll (the right shoulder up, by FK)"
				)
				expect.near(
					ReceiveContact.tiltRoll(ROOT.UpVector, ROOT, 3, 1, Pt),
					Pt.TiltSide,
					1e-9,
					"side clamped to 1"
				)
				expect.near(
					ReceiveContact.tiltRoll(-ROOT.RightVector, ROOT, 1, 1, Pt),
					Pt.TiltMax,
					1e-9,
					"total <= TiltMax"
				)
				expect.equal(
					ReceiveContact.tiltRoll(nr, ROOT, 1, 0, Pt),
					0,
					"share 0 -> level (the normal's term too)"
				)
				expect.near(
					ReceiveContact.tiltRoll(nr, ROOT, 0, 0.5, Pt),
					0.5 * ReceiveContact.tilt(nr, ROOT, Pt),
					1e-9,
					"the normal's term x share (level while stepping)"
				)
				expect.equal(ReceiveContact.tiltRoll(nr, ROOT, 0 / 0, 0 / 0, Pt), 0, "NaN -> 0")
				expect.near(
					ReceiveContact.tiltRoll(ROOT.UpVector, ROOT, 1, 0.5, Pt),
					Pt.TiltSide * 0.5,
					1e-9,
					"roll x share"
				)
				-- the land: the latest of the commit, the shuffle's last plant, the body step (tc - IkFull)
				expect.equal(
					ReceiveContact.tiltLand(1, nil, 2, Pt),
					2 - Pt.IkFull,
					"the body step lands at tc - IkFull"
				)
				expect.equal(ReceiveContact.tiltLand(1, 2.5, 2, Pt), 2.5, "a later shuffle plant wins")
				expect.equal(ReceiveContact.tiltLand(3, 2.5, 2, Pt), 3, "a late commit wins")
				expect.equal(ReceiveContact.tiltLand(1, 0 / 0, 0 / 0, Pt), 1, "NaN parts skipped")
				-- the share: 0 before the land (a foot in the air), smoothstep over TiltIn, x the ease-out
				expect.equal(ReceiveContact.tiltShare(0.99, 1, 1, Pt), 0, "before the land: level")
				expect.near(ReceiveContact.tiltShare(1 + Pt.TiltIn / 2, 1, 1, Pt), 0.5, 1e-9, "half-way: 0.5")
				expect.near(ReceiveContact.tiltShare(5, 1, 1, Pt), 1, 1e-12, "settled: 1")
				expect.near(ReceiveContact.tiltShare(5, 1, 0.5, Pt), 0.5, 1e-9, "x smooth(out)")
				expect.equal(ReceiveContact.tiltShare(5, nil, 1, Pt), 0, "no land -> 0")
				expect.equal(ReceiveContact.tiltShare(5, 0 / 0, 1, Pt), 0, "NaN land -> 0")
				-- the ease-out phase
				expect.near(ReceiveContact.tiltOut(0, true, 0.03, Pt), 0.2, 1e-9, "held: rises dt / TiltIn")
				expect.near(
					ReceiveContact.tiltOut(0.5, false, 0.03, Pt),
					0.3,
					1e-9,
					"not held: falls dt / TiltIn"
				)
				expect.equal(ReceiveContact.tiltOut(1, true, 1, Pt), 1, "clamped")
				expect.equal(ReceiveContact.tiltOut(0 / 0, true, 0 / 0, Pt), 0, "NaN -> 0")
				-- lever 2 (PelvisRoll, built at 0): the near hip down, the Waist carries it back, the feet stay
				local pv = ReceiveContact.applyPelvis(STANCE, -12, LEGS, Pt)
				local a0, a1 = ankles(STANCE), ankles(pv)
				local r0 = (((STANCE.Root or {}) :: any).roll or 0)
					+ (((STANCE.Waist or {}) :: any).roll or 0)
				local r1 = ((pv.Root :: any).roll or 0) + ((pv.Waist :: any).roll or 0)
				expect.near(
					r1,
					r0,
					1e-9,
					"pelvis: Root + Waist roll unchanged (the shoulder line is item 1's)"
				)
				expect.near(
					((pv.Root :: any).roll or 0) - (((STANCE.Root or {}) :: any).roll or 0),
					-12,
					1e-9,
					"pelvis: Root roll -12"
				)
				expect.truthy(
					(a1.Left - a0.Left).Magnitude <= 0.03 and (a1.Right - a0.Right).Magnitude <= 0.03,
					"pelvis: the feet stay planted"
				)
				expect.truthy(
					ReceiveContact.applyPelvis(STANCE, 0, LEGS, Pt) == STANCE,
					"pelvis 0 -> the pose itself"
				)
				expect.near(
					Config.Anim.ReceiveContact.PelvisRoll,
					0,
					1e-12,
					"PelvisRoll built at 0 (A-214 item 2: it buys no reach)"
				)
				-- lever 1: the hips over the feet: the side cap grows by half the body layer's step
				local shift = Vector3.new(0.3, 0, 0)
				expect.near(
					ReceiveContact.rigidCaps(shift, Pt, 0.8).side,
					Pt.HipShift + 0.4 - 0.3,
					1e-6,
					"lever 1: side cap + step / 2"
				)
				expect.near(
					ReceiveContact.rigidCaps(shift, Pt).side,
					Pt.HipShift - 0.3,
					1e-6,
					"no step: as before"
				)
				expect.near(
					ReceiveContact.rigidCaps(shift, Pt, 0 / 0).side,
					Pt.HipShift - 0.3,
					1e-6,
					"NaN step: none"
				)
				expect.near(
					ReceiveContact.rigidCaps(shift, Pt, 0.8).back,
					ReceiveContact.rigidCaps(shift, Pt).back,
					1e-12,
					"lever 1: only the side cap"
				)
				local bud = ReceiveContact.budget(Vector3.new(-1.25, 0, 0), Pt)
				expect.near(
					ReceiveContact.tiltSide(bud, Pt),
					-1.25 / Pt.LungeReach,
					1e-9,
					"side = lunge.X / LungeReach"
				)
				-- the balls
				local balls = table.clone(STUDIO_BALLS)
				table.insert(balls, { "wide-right-4.5", 4.5, 0.2 })
				table.insert(balls, { "wide-left-5.0", -5.0, 0.2 })
				table.insert(balls, { "wide-right-5.5", 5.5, 0.2 })
				local base0 = ankles(STANCE)
				local lines = {}
				for _, fps in FPS do
					local dt = 1 / fps
					local worstStep, worstAir, worstRatio, worstFull = 0, 0, math.huge, math.huge
					local worstHover, hovers = 0, 0
					local parts = {}
					for _, ball in balls do
						local side0 = ball[2] :: number
						local traj = ballTraj(side0, ball[3] :: number)
						local st: ReceiveContact.FrameState = {}
						local prev: ReceiveContact.BodyPrev? = nil
						local commit: number? = nil
						local feetT0: number? = nil
						local lastRoll: number? = nil
						local best, atC, cmdC, sC, sideC = math.huge, 0, 0, 0, 0
						for i = 0, math.floor(1.1 * fps) do
							local t = T0 + i * dt
							local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, Pt)
							if f then
								local pose, base = STANCE, base0
								local fw = f.fw
								local at: ReceiveContact.FeetAt? = nil
								if fw and fw.kind == "Shuffle" then
									feetT0 = feetT0 or f.fwT0
									at = ReceiveContact.footworkAt(fw, t - (feetT0 :: number))
									pose, base = ReceiveContact.footLayer(pose, at :: any, LEGS, base0, Pt)
								end
								local layered, info = ReceiveContact.body(
									pose,
									f.b,
									f.zones,
									f.bw,
									LEGS,
									base,
									Pt,
									prev,
									dt,
									f.gate
								)
								prev = if info
									then { shift = info.shift, want = info.want, pose = info.pose, w = info.w }
									else nil
								-- a foot of the plan in the air, measured: a shuffle foot swinging, or the body layer's near foot
								-- on its ramp (lifted StepLift x sin(pi x the ungated ramp) while the ramp is < 1). A-216 item
								-- 3: `hover` = the near foot drawn above its plant after the ramp is full (a reach gate < 1
								-- held it at the gated weight's lift before: 0.27 at 144); asserted 0 below
								local ramp = ReceiveContact.bodyWeight(t, f.tcRead, dt, Pt)
								local stepping = info ~= nil and info.near ~= nil and f.bw > 1e-4
								local aired = (at ~= nil and not (at :: ReceiveContact.FeetAt).planted)
									or (stepping and ramp < 1 - 1e-6)
								local hover = false
								if stepping and not aired and info and info.near then
									local nearSide = info.near :: string
									local up = (ankles(layered)[nearSide] :: Vector3).Y
										- ((base :: any)[nearSide] :: Vector3).Y
									hover = up > 1e-3
								end
								commit = commit or t
								local last = if fw and fw.kind == "Shuffle" then fw.steps[#fw.steps] else nil
								local land = ReceiveContact.tiltLand(
									commit :: number,
									if last then (feetT0 :: number) + last.t1 else nil,
									f.tcRead,
									Pt
								)
								local sm = ReceiveContact.tiltShare(t, land, 1, Pt)
								local side = ReceiveContact.tiltSide(f.b, Pt)
								local roll = ReceiveContact.tiltRoll(f.n, ROOT, side, sm, Pt)
									* math.clamp(f.w, 0, 1)
								expect.truthy(math.abs(roll) <= Pt.TiltMax + 1e-9, `{ball[1]}: <= TiltMax`)
								if lastRoll then
									worstStep = math.max(worstStep, math.abs(roll - lastRoll))
								end
								lastRoll = roll
								local q = ReceiveContact.applyTilt(layered, roll, 1)
								local d = shoulderDiff(q)
								if aired and t <= f.tc then -- pre-contact (BodyAnimator eases the tilt out from the touch)
									worstAir = math.max(worstAir, math.abs(d))
								elseif hover and t <= f.tc then
									worstHover = math.max(worstHover, math.abs(d))
									hovers += 1
								end
								if math.abs(t - f.tc) < best then
									best, atC, sC, sideC = math.abs(t - f.tc), d * -math.sign(side0), sm, side
									-- the side term's command at contact (its angle x w), on this pose's shoulder line
									cmdC = spacing(layered)
										* math.sin(
											math.rad(
												math.abs(Pt.TiltSide * side * sm * math.clamp(f.w, 0, 1))
											)
										)
								end
							end
						end
						if math.abs(side0) >= 1 then
							expect.truthy(
								atC >= 0.8 * cmdC - 1e-9,
								`{ball[1]} @ {fps}: ball-side up {atC} >= 80 % of {cmdC}`
							)
							if cmdC > 1e-6 then
								worstRatio = math.min(worstRatio, atC / cmdC)
							end
							if math.abs(sideC) >= 0.9 and sC >= 1 - 1e-6 then
								worstFull = math.min(worstFull, atC)
								expect.truthy(
									atC >= 0.25,
									`{ball[1]} @ {fps}: s 1, |side| >= 0.9: >= 0.25 ({atC})`
								)
							end
						end
						if fps == 60 then
							table.insert(
								parts,
								string.format(
									"%s side %.2f s %.2f dy %.3f (cmd %.3f)",
									ball[1],
									sideC,
									sC,
									atC,
									cmdC
								)
							)
						end
					end
					expect.truthy(
						worstStep <= 12,
						`{fps} fps: the roll's step <= 12 deg a frame ({worstStep})`
					)
					expect.truthy(
						worstAir <= 0.03,
						`{fps} fps: level while a foot is in the air ({worstAir})`
					)
					-- A-216 item 3: no near foot hovers after the ramp, so the tilt never runs with a foot in the air
					expect.equal(hovers, 0, `{fps} fps: no hovering near foot (worst |dy| {worstHover})`)
					table.insert(
						lines,
						string.format(
							"%d fps: worst step %.2f deg, worst |dy| in the air %.4f, worst rise / command %.2f, worst full-s rise %s; hovering near foot (pre-contact, A-216 item 3) %d frames, worst |dy| %.3f",
							fps,
							worstStep,
							worstAir,
							worstRatio,
							if worstFull < math.huge
								then string.format("%.3f", worstFull)
								else "- (no ball at s 1, |side| >= 0.9)",
							hovers,
							worstHover
						)
					)
					if #parts > 0 then
						table.insert(
							lines,
							"  60 fps at contact (dy + = ball-side up): " .. table.concat(parts, ", ")
						)
					end
				end
				print("[A-214] row 64b:\n" .. table.concat(lines, "\n"))
				-- the wiring
				local ba = fs.readFile("src/client/Controllers/BodyAnimator.luau")
				for _, needle in
					{
						"ReceiveContact.tiltRoll(",
						"ReceiveContact.tiltOut(st.rcTiltOut, planLive, dt, rcP)",
						"ReceiveContact.tiltShare(now, st.rcLand, st.rcTiltOut, rcP)",
						"now + (f.tcRead - path.t),",
						"now + math.max(rcP.TiltIn, 0) * st.rcTiltOut",
						'"rcLand",',
						'"rcTiltOut",',
						"ReceiveContact.rigidCaps(bodyShift, rcP, bodyStep)",
					}
				do
					expect.truthy(string.find(ba, needle, 1, true) ~= nil, `BodyAnimator has {needle}`)
				end
				local list = fs.readFile("src/shared/TuneList.luau")
				for _, k in { "TiltSide", "TiltIn", "PelvisRoll" } do
					expect.truthy(
						string.find(list, `"Anim.ReceiveContact.{k}"`, 1, true) ~= nil,
						`{k} listed`
					)
				end
			end
		)

		-- A-216 item 3 (SIDE_RECEIVE.md §1 item 5: the feet stop before contact): the body layer's step lift reads the
		-- ungated ramp (bodyWeight; `gate` = the reach gate in bw), so over the last StepStop before tc no foot is in the air
		-- on any ball, the gated wide balls included, Rigid 0 (live) and Rigid 1, at 30 / 60 / 144. Built in: the mutant
		-- `liftOnBw` (the lift on the gated weight, the old code) must put a foot back in the air (the row checks it fails).
		test(
			"row 64c (A-216 item 3): the near foot is down over the last StepStop before contact on every ball, gated "
				.. "ones included (Rigid 0 and 1, 30 / 60 / 144); the lift-on-bw mutant fails",
			function()
				local balls = table.clone(STUDIO_BALLS)
				for _, w in
					{ { "wide-right-4.5", 4.5 }, { "wide-left-5.0", -5.0 }, { "wide-right-5.5", 5.5 } }
				do
					table.insert(balls, { w[1], w[2], 0.2 })
				end
				table.insert(balls, { "wide-left-6.5", -6.5, 0.2 })
				table.insert(balls, { "wide-right-low-5.5", 5.5, -1.2 })
				local base0 = ankles(STANCE)
				-- the worst foot height (above the ankle point the layer planted it from) over [tc - StepStop, tc]
				local function run(
					params: ReceiveContact.Params,
					fps: number,
					ball: any
				): (number, number, number)
					local dt = 1 / fps
					local traj = ballTraj(ball[2] :: number, ball[3] :: number)
					local st: ReceiveContact.FrameState = {}
					local prev: ReceiveContact.BodyPrev? = nil
					local feetT0: number? = nil
					local worst, gated, frames = 0, 0, 0
					for i = 0, math.floor(1.1 * fps) do
						local t = T0 + i * dt
						local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, params)
						if f then
							local pose, base = STANCE, base0
							local fw = f.fw
							if fw and fw.kind == "Shuffle" then
								feetT0 = feetT0 or f.fwT0
								local at = ReceiveContact.footworkAt(fw, t - (feetT0 :: number))
								pose, base = ReceiveContact.footLayer(pose, at, LEGS, base0, params)
							end
							local layered, info = ReceiveContact.body(
								pose,
								f.b,
								f.zones,
								f.bw,
								LEGS,
								base,
								params,
								prev,
								dt,
								f.gate
							)
							prev = if info
								then { shift = info.shift, want = info.want, pose = info.pose, w = info.w }
								else nil
							if t >= f.tc - params.StepStop - 1e-9 and t <= f.tc + 1e-9 then
								frames += 1
								if f.gate < 1 - 1e-6 then
									gated += 1
								end
								local a = ankles(layered)
								for _, side in { "Left", "Right" } do
									worst = math.max(
										worst,
										(a[side] :: Vector3).Y - ((base :: any)[side] :: Vector3).Y
									)
								end
							end
						end
					end
					return worst, gated, frames
				end
				local lines = {}
				local allGated = 0
				for _, rig in { { "Rigid 0", P }, { "Rigid 1", P1 } } do
					for _, fps in FPS do
						local worst, worstName, gatedBalls, frames, mut = 0, "-", 0, 0, 0
						for _, ball in balls do
							local h, g, n = run(rig[2], fps, ball)
							frames += n
							expect.truthy(n >= 1, `{rig[1]} {ball[1]} @ {fps}: frames in the last StepStop`)
							expect.truthy(h <= 1e-3, `{rig[1]} {ball[1]} @ {fps}: no foot in the air ({h})`)
							if h > worst then
								worst, worstName = h, ball[1]
							end
							if g > 0 then
								gatedBalls += 1
								allGated += 1
								ReceiveContact._mutateForTests("liftOnBw", true)
								local hm = run(rig[2], fps, ball)
								ReceiveContact._mutateForTests("liftOnBw", false)
								mut = math.max(mut, hm)
							end
						end
						expect.truthy(
							mut > 0.05,
							`{rig[1]} @ {fps}: the liftOnBw mutant puts a foot in the air ({mut})`
						)
						table.insert(
							lines,
							string.format(
								"  %s @ %3d fps: worst foot height %.4f (%s) over %d frames; gated balls %d; mutant liftOnBw %.3f",
								rig[1],
								fps,
								worst,
								worstName,
								frames,
								gatedBalls,
								mut
							)
						)
					end
				end
				expect.truthy(allGated >= 6, `gated balls in the window (>= 1 per rig x fps): {allGated}`)
				print("[A-216] row 64c (the last StepStop before tc):\n" .. table.concat(lines, "\n"))
			end
		)

		-- A-212 (was pending Q-161): the step-close lands every foot where planned on our rig, frame by frame at 30 / 60 /
		-- 144, through the forward shuffle, the hold and the step back
		test(
			"row 61b (A-212): every planted foot stays on its plant (<= 0.05), <= StepFlat from its hip, no folded hips, "
				.. "the feet never cross, the hips travel as planned, the last plant >= StepStop before contact",
			function()
				local base = ankles(STANCE)
				local off0 = ((STANCE.Root or {}) :: PoseMath.JointPose).offset or Vector3.zero
				local rootX0, rootY0 = off0.X, off0.Y
				-- the receive keys' own Root Y range (the Stance and the Receive shot's keys)
				local lowY = rootY0
				for _, k in Config.Anim.OneShots.Receive.Keys do
					local kp = if k.pose == "@from" or k.pose == "@hold"
						then STANCE
						else PoseMath.expand(Config.Anim.Poses[k.pose])
					local y = (((kp.Root or {}) :: PoseMath.JointPose).offset or Vector3.zero).Y
					lowY = math.min(lowY, y)
				end
				-- a foot at StepFlat is just past LegReach at the Stance's hip height: pinFeet may sink the hips a little
				-- on the widest frames (0.055 measured; bound 0.06); Q-161's fold was 1.44
				local SINK = 0.06
				local lines = {}
				for _, fps in FPS do
					local dt = 1 / fps
					local worstPlant, worstFlat, worstY, worstGap, worstTravel = 0, 0, math.huge, math.huge, 0
					for _, d in { -5.5, -4.5, -3.5, 3.2, 3.5, 4.5, 5.5 } do
						for _, lead in { P.ShuffleTime, 0.8, 1.2 } do
							local fw =
								ReceiveContact.footwork(d, lead, P, ReceiveContact.stanceOf(STANCE, LEGS, P))
							local tag0 = `{fps} fps d {d} lead {lead}`
							expect.equal(fw.kind, "Shuffle", tag0)
							local planned = math.sign(d) * math.min(math.abs(d) - P.NoStep, P.Travel)
							local lastLand = fw.steps[#fw.steps].t1
							expect.truthy(
								lastLand <= lead - P.StepStop + 1e-9,
								`{tag0}: last plant >= StepStop before`
							)
							local backAt = ReceiveContact.backFrom(fw, lead + P.IkRelease)
							local bs = ReceiveContact.backStep(fw, P)
							local plant: { [string]: Vector3? } = {}
							for i = 0, math.ceil((backAt + #fw.back * bs) * fps) + 1 do
								local t = i * dt
								local tag = `{tag0} t {string.format("%.3f", t)}`
								local at = ReceiveContact.footworkAt(fw, t, backAt, bs)
								local out, targets = ReceiveContact.footLayer(STANCE, at, LEGS, base, P)
								local a = ankles(out)
								local rootJ = (out.Root or {}) :: PoseMath.JointPose
								local rootCF = PoseMath.toCFrame("Root", rootJ)
								local off = rootJ.offset or Vector3.zero
								worstY = math.min(worstY, off.Y)
								for _, side in { "Left", "Right" } do
									local ankle = a[side] :: Vector3
									if at.lift[side] <= 0 then
										local tgt = (targets :: any)[side] :: Vector3
										local miss = (ankle - tgt).Magnitude
										local first = plant[side] or ankle
										plant[side] = first
										local skate = (ankle - (first :: Vector3)).Magnitude
										worstPlant = math.max(worstPlant, miss, skate)
										expect.truthy(miss <= 0.05, `{tag} {side}: on its plant ({miss})`)
										expect.truthy(skate <= 0.05, `{tag} {side}: no skate ({skate})`)
										local hip = rootCF
											* Vector3.new(
												if side == "Left"
													then -LEGS.hipHalfWidth
													else LEGS.hipHalfWidth,
												0,
												0
											)
										local flat =
											Vector3.new(ankle.X - hip.X, 0, ankle.Z - hip.Z).Magnitude
										worstFlat = math.max(worstFlat, flat)
										expect.truthy(
											flat <= P.StepFlat + 0.01,
											`{tag} {side}: <= StepFlat ({flat})`
										)
									else
										plant[side] = nil
									end
								end
								local gap = (a.Right :: Vector3).X - (a.Left :: Vector3).X
								worstGap = math.min(worstGap, gap)
								expect.truthy(
									gap >= 2 * LEGS.hipHalfWidth - 0.01,
									`{tag}: the feet never cross ({gap})`
								)
								expect.truthy(
									off.Y >= lowY - SINK,
									`{tag}: no folded hips (Root Y {off.Y} vs {lowY})`
								)
								if t >= lastLand and t <= backAt then
									local tr = math.abs(off.X - rootX0 - planned)
									worstTravel = math.max(worstTravel, tr)
									expect.truthy(tr <= 0.05, `{tag}: the hips travel as planned ({tr})`)
								end
							end
						end
					end
					table.insert(
						lines,
						string.format(
							"%d fps: plant / skate %.4f, flat from hip %.3f (StepFlat %.2f), Root Y >= %.3f (keys %.3f), "
								.. "gap >= %.3f, travel err %.4f",
							fps,
							worstPlant,
							worstFlat,
							P.StepFlat,
							worstY,
							lowY,
							worstGap,
							worstTravel
						)
					)
				end
				print("[A-212] row 61b:\n" .. table.concat(lines, "\n"))
			end
		)

		-- R-220 item 3: the plan latched on a frame where the Receive hold is still blending in from Idle (the player's hold
		-- blends over Anim.PlayerHoldBlendIn). BodyAnimator plans from `stanceOf(pose)` and latches `feet.base` from the
		-- same frame's ankles; the hold then reaches full weight under the shuffle. Once it has: row 61b's invariants, and
		-- the plan is the full Stance's (pairs as NominalStance). Run's exit: no path since T-215 (Roblox's Animate run
		-- plays, our run pose is off), so Idle is the only blend-from pose.
		test(
			"row 65 (R-220): a plan latched mid-blend (Idle -> Stance at 0.3 / 0.6) keeps row 61b's invariants once the "
				.. "hold is in, and plans the Stance's pairs",
			function()
				local IDLE = PoseMath.expand(Config.Anim.Poses.Idle)
				local blendIn = Config.Anim.PlayerHoldBlendIn
				local function holdAt(w: number): PoseMath.Pose
					return PoseMath.lerpPose(IDLE, STANCE, math.clamp(w, 0, 1))
				end
				local off0 = ((STANCE.Root or {}) :: PoseMath.JointPose).offset or Vector3.zero
				local rootX0 = off0.X
				local lowY = off0.Y
				for _, k in Config.Anim.OneShots.Receive.Keys do
					local kp = if k.pose == "@from" or k.pose == "@hold"
						then STANCE
						else PoseMath.expand(Config.Anim.Poses[k.pose])
					local y = (((kp.Root or {}) :: PoseMath.JointPose).offset or Vector3.zero).Y
					lowY = math.min(lowY, y)
				end
				local SINK = 0.06
				local lines = {}
				for _, w0 in { 0.3, 0.6 } do
					for _, fps in FPS do
						local dt = 1 / fps
						local worstPlant, worstFlat, worstGap, worstY, worstTravel =
							0, 0, math.huge, math.huge, 0
						local pairsSeen = -1
						for _, d in { -5.5, -3.5, 3.5, 5.5 } do
							for _, lead in { P.ShuffleTime, 1.2 } do
								local tag0 = `w0 {w0} {fps} fps d {d} lead {lead}`
								-- the latch frame (BodyAnimator's order: stanceOf(pose) on the plan's frame, the base
								-- from the first drawn frame's ankles)
								local latched = holdAt(w0)
								local fw = ReceiveContact.footwork(
									d,
									lead,
									P1,
									ReceiveContact.latchStance(latched, STANCE, false, LEGS, P1)
								)
								local nominal =
									ReceiveContact.footwork(d, lead, P1, ReceiveContact.NominalStance)
								expect.equal(fw.kind, "Shuffle", tag0)
								expect.equal(fw.pairs, nominal.pairs, `{tag0}: the Stance's pairs`)
								pairsSeen = fw.pairs
								local planned = math.sign(d) * math.min(math.abs(d) - P1.NoStep, P1.Travel)
								local lastLand = fw.steps[#fw.steps].t1
								local backAt = ReceiveContact.backFrom(fw, lead + P1.IkRelease)
								local bs = ReceiveContact.backStep(fw, P1)
								local base: any = nil
								local plant: { [string]: Vector3? } = {}
								for i = 0, math.ceil((backAt + #fw.back * bs) * fps) + 1 do
									local t = i * dt
									local hw = w0
										+ (1 - w0) * (if blendIn > 0 then t / ((1 - w0) * blendIn) else 1)
									local pose = holdAt(hw)
									local at = ReceiveContact.footworkAt(fw, t, backAt, bs)
									local pin
									pin, base = ReceiveContact.feetBase(base, pose, hw >= 1, LEGS)
									local out, targets = ReceiveContact.footLayer(pose, at, LEGS, pin, P1)
									if hw >= 1 then
										local tag = `{tag0} t {string.format("%.3f", t)}`
										local a = ankles(out)
										local rootJ = (out.Root or {}) :: PoseMath.JointPose
										local rootCF = PoseMath.toCFrame("Root", rootJ)
										local off = rootJ.offset or Vector3.zero
										worstY = math.min(worstY, off.Y)
										for _, side in { "Left", "Right" } do
											local ankle = a[side] :: Vector3
											if at.lift[side] <= 0 then
												local tgt = (targets :: any)[side] :: Vector3
												local miss = (ankle - tgt).Magnitude
												local first = plant[side] or ankle
												plant[side] = first
												local skate = (ankle - (first :: Vector3)).Magnitude
												worstPlant = math.max(worstPlant, miss, skate)
												expect.truthy(
													miss <= 0.05,
													`{tag} {side}: on its plant ({miss})`
												)
												expect.truthy(
													skate <= 0.05,
													`{tag} {side}: no skate ({skate})`
												)
												local hip = rootCF
													* Vector3.new(
														if side == "Left"
															then -LEGS.hipHalfWidth
															else LEGS.hipHalfWidth,
														0,
														0
													)
												local flatD =
													Vector3.new(ankle.X - hip.X, 0, ankle.Z - hip.Z).Magnitude
												worstFlat = math.max(worstFlat, flatD)
												expect.truthy(
													flatD <= P1.StepFlat + 0.01,
													`{tag} {side}: <= StepFlat ({flatD})`
												)
											else
												plant[side] = nil
											end
										end
										local gap = (a.Right :: Vector3).X - (a.Left :: Vector3).X
										worstGap = math.min(worstGap, gap)
										expect.truthy(
											gap >= 2 * LEGS.hipHalfWidth - 0.01,
											`{tag}: the feet never cross ({gap})`
										)
										expect.truthy(
											off.Y >= lowY - SINK,
											`{tag}: no folded hips (Root Y {off.Y} vs {lowY})`
										)
										if t >= lastLand and t <= backAt then
											local tr = math.abs(off.X - rootX0 - planned)
											worstTravel = math.max(worstTravel, tr)
											expect.truthy(
												tr <= 0.05,
												`{tag}: the hips travel as planned ({tr})`
											)
										end
									end
								end
							end
						end
						table.insert(
							lines,
							string.format(
								"w0 %.1f %d fps: pairs %d, plant / skate %.4f, flat %.3f, gap >= %.3f, Root Y >= %.3f, "
									.. "travel err %.4f",
								w0,
								fps,
								pairsSeen,
								worstPlant,
								worstFlat,
								worstGap,
								worstY,
								worstTravel
							)
						)
					end
				end
				-- the wiring: BodyAnimator plans from the hold's target while it blends, the base latches once settled
				local ba = fs.readFile("src/client/Controllers/BodyAnimator.luau")
				for _, needle in
					{
						"st.holdK, st.holdTarget = k, target.pose",
						"then ReceiveContact.latchStance(",
						"ReceiveContact.feetBase(feet.base, pose, st.holdK >= 1 - 1e-6, rigidLegs() :: any)",
						"feet.base = keep",
						'"holdK",',
						'"holdTarget",',
					}
				do
					expect.truthy(string.find(ba, needle, 1, true) ~= nil, `BodyAnimator has {needle}`)
				end
				expect.truthy(
					string.find(ba, "ReceiveContact.stanceOf(pose, rigidLegs()", 1, true) == nil,
					"no plan from the live pose's stanceOf"
				)
				print("[R-220] row 65:\n" .. table.concat(lines, "\n"))
			end
		)

		-- the pipeline as BodyAnimator runs it with Rigid 1 (frame -> footLayer -> body (from the moved ankles) -> lean ->
		-- rigidReceive): the contact gap with / without the footwork, the 10 Studio balls + three wider waist balls
		test(
			"row 62 (T-208 part A step 2): the contact gap with / without the step-shuffle; the wiring (source)",
			function()
				local legsR = {
					hipHalfWidth = LEGS.hipHalfWidth,
					thigh = LEGS.thigh,
					shin = LEGS.shin,
					reach = LEGS.reach,
				}
				local balls = table.clone(STUDIO_BALLS)
				table.insert(balls, { "wide-right-4.5", 4.5, 0.2 })
				table.insert(balls, { "wide-left-5.0", -5.0, 0.2 })
				table.insert(balls, { "wide-right-5.5", 5.5, 0.2 })
				-- tilted: T-208 item 2 as BodyAnimator runs it with Rigid 1 (the zone keys' roll out, the tilt in place of
				-- the lean); withFeet alone keeps A-212's pipeline (the lean) so its numbers stay comparable
				-- A-214: `opt` = the tilted pipeline as BodyAnimator runs it now: tiltRoll gated by the phase (side TiltSide;
				-- 0 = the normal's term only) and `lever` = the hips over the feet (rigidCaps + the body layer's step / 2)
				local function run(
					ball: { any },
					fps: number,
					withFeet: boolean,
					tilted: boolean?,
					opt: { side: number, lever: boolean, pelvis: number? }?
				): (number, string, number?, string)
					local dt = 1 / fps
					local Pt: ReceiveContact.Params = table.clone(P1)
					Pt.TiltSide = if opt then opt.side else 0
					Pt.PelvisRoll = if opt then opt.pelvis or 0 else 0
					local commit: number? = nil
					local traj = ballTraj(ball[2] :: number, ball[3] :: number)
					local st: ReceiveContact.FrameState = {}
					local prev: ReceiveContact.BodyPrev? = nil
					local hip = Vector3.zero
					local carryK: number?, carryRoot: Vector3? = nil, nil -- A-217 item 3
					local solvedPrev: { [string]: { number } } = {}
					local base0 = ankles(STANCE)
					local feetT0: number? = nil
					local best, gap, kind = math.huge, math.huge, "-"
					-- R-220: the gap at the two frames bracketing tc and interpolated at tc; the plan at its latch
					local prevT: number?, prevG: number? = nil, nil
					local interp: number? = nil
					local planStr = "-"
					for i = 0, math.floor(1.1 * fps) do
						local t = T0 + i * dt
						local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, if withFeet then P1 else P)
						if f then
							local pose, base = STANCE, base0
							local fw = f.fw
							if fw then
								kind = fw.kind
								if planStr == "-" then
									planStr = string.format(
										"pairs %d step %.3f travel %.2f lead %.3f",
										fw.pairs,
										fw.stepTime,
										fw.travel,
										f.tc - (f.fwT0 :: number)
									)
								end
							end
							if fw and fw.kind == "Shuffle" then
								feetT0 = feetT0 or f.fwT0
								local at = ReceiveContact.footworkAt(fw, t - (feetT0 :: number))
								pose, base = ReceiveContact.footLayer(pose, at, LEGS, base0, P1)
							end
							local layered, info = ReceiveContact.body(
								pose,
								f.b,
								f.zones,
								f.bw,
								LEGS,
								base,
								if tilted then P1 else P,
								prev,
								dt,
								f.gate
							)
							prev = if info
								then { shift = info.shift, want = info.want, pose = info.pose, w = info.w }
								else nil
							local need = math.clamp(
								Vector3.new(f.b.spine.X, 0, f.b.spine.Z).Magnitude
									/ ReceiveContact.leanReach(P),
								0,
								1
							)
							local leaned: PoseMath.Pose
							if tilted and opt then
								-- A-214 item 1 as BodyAnimator: s from the time every foot is down (the commit, the shuffle's
								-- last plant, the body layer's step at tcRead - IkFull); the contact is ahead (out 1)
								commit = commit or t
								local last = if fw and fw.kind == "Shuffle" then fw.steps[#fw.steps] else nil
								local land = ReceiveContact.tiltLand(
									commit :: number,
									if last then (feetT0 :: number) + last.t1 else nil,
									f.tcRead,
									Pt
								)
								local sh = ReceiveContact.tiltShare(t, land, 1, Pt)
								local sd = ReceiveContact.tiltSide(f.b, Pt)
								local pv = ReceiveContact.applyPelvis(
									layered,
									-Pt.PelvisRoll * sh * sd * math.clamp(f.w, 0, 1),
									LEGS,
									Pt
								)
								leaned = ReceiveContact.applyTilt(
									pv,
									ReceiveContact.tiltRoll(f.n, ROOT, sd, sh, Pt),
									f.w
								)
							else
								leaned = ArmReach.lean(
									"Receive",
									ROOT,
									layered,
									f.target,
									RIG,
									P.MaxLean * need,
									f.w
								)
							end
							-- A-217 (as BodyAnimator): the elbows ease to ElbowSet; k and the final Root are carried at HipStep
							leaned = ReceiveContact.setElbows(
								leaned,
								ReceiveContact.elbowSet(ReceiveContact.elbowHold(leaned), t, f.tc, P),
								f.w
							)
							local body, solved, ri = ArmReach.rigidReceive(
								ROOT,
								leaned,
								f.target,
								RIG,
								P.Proximal,
								ReceiveContact.rigidCaps(
									if info then info.shift else nil,
									P,
									if opt and opt.lever and info then info.step else nil
								),
								legsR,
								f.w,
								hip,
								P.HipStep * dt,
								{ k = carryK, kMove = P.HipSpeed * dt, root = carryRoot }
							)
							hip = ri.shift
							carryK, carryRoot = ri.k, ri.root
							solved = ReceiveContact.limitPair(
								solvedPrev,
								solved,
								ReceiveContact.stepLimit(dt, t, f.tc, P)
							)
							solvedPrev = solved
							local posed = body
							for _, side in ArmReach.Arms.Receive do
								local a = solved[side]
								posed = ArmReach.apply(posed, side, a[1], a[2], a[3], a[4], f.w)
							end
							local torso = ArmReach.torsoFrame(ROOT, posed, RIG)
							local gNow = (ArmReach.platformPoint(torso, posed, RIG, P.Proximal) - f.target).Magnitude
							if math.abs(t - f.tc) < best and f.w > 1e-3 then
								best = math.abs(t - f.tc)
								gap = gNow
							end
							if interp == nil and prevT and prevG and prevT <= f.tc and t >= f.tc then
								local a = if t > prevT then (f.tc - prevT) / (t - prevT) else 0
								interp = prevG + a * (gNow - prevG)
							end
							prevT, prevG = t, gNow
						end
					end
					return gap, kind, interp, planStr
				end
				local lines = {}
				-- R-220: every ball's three gaps at each rate, for the cross-rate bound
				local at: { [string]: { [number]: { number } } } = {}
				local plans: { string } = {}
				local a214: { string } = {}
				for _, fps in FPS do
					local parts = {}
					local within0, within1, within2 = 0, 0, 0
					for _, ball in balls do
						local g0 = run(ball, fps, false)
						local g1, kind, i1, plan = run(ball, fps, true)
						-- A-214: TiltSide 0 / 12 x lever 1 off / on, + lever 2 (PelvisRoll 12); v[4] (TiltSide 12 + lever 1,
						-- PelvisRoll 0) is what BodyAnimator runs with Rigid 1 now
						local v = {
							run(ball, fps, true, true, { side = 0, lever = false }),
							run(ball, fps, true, true, { side = 12, lever = false }),
							run(ball, fps, true, true, { side = 0, lever = true }),
							run(ball, fps, true, true, { side = 12, lever = true }),
							run(ball, fps, true, true, { side = 12, lever = true, pelvis = 12 }),
						}
						local g2 = v[4]
						expect.truthy(g2 == g2 and g2 < math.huge, `{ball[1]} @ {fps}: tilted gap measured`)
						-- R-220: the frame nearest tc vs the gap interpolated at tc (the T0 grid puts a frame on tc)
						expect.truthy(i1 ~= nil, `{ball[1]} @ {fps}: a frame pair brackets tc`)
						expect.near(g1, i1 :: number, 0.02, `{ball[1]} @ {fps}: nearest = interpolated at tc`)
						local name = ball[1] :: string
						at[name] = at[name] or {}
						at[name][fps] = { g0, g1, v[1], v[2], v[3], v[4], v[5] }
						if fps == 60 then
							table.insert(
								a214,
								string.format(
									"%s %s lean %.2f | T0 %.2f T12 %.2f | T0+L %.2f T12+L %.2f | +P12 %.2f",
									name,
									kind,
									g1,
									v[1],
									v[2],
									v[3],
									v[4],
									v[5]
								)
							)
						end
						if kind == "Shuffle" then
							table.insert(plans, string.format("%s %d fps: %s", name, fps, plan))
						end
						within0 += if g0 <= 0.15 then 1 else 0
						within1 += if g1 <= 0.15 then 1 else 0
						within2 += if g2 <= 0.15 then 1 else 0
						if kind == "Shuffle" then
							expect.truthy(
								g1 <= g0 + 1e-3,
								`{ball[1]} @ {fps}: the shuffle never widens the gap ({g0} -> {g1})`
							)
						else
							expect.near(g1, g0, 1e-6, `{ball[1]} @ {fps}: no shuffle, the same gap`)
						end
						table.insert(
							parts,
							string.format("%s %s %.2f->%.2f->%.2f", ball[1], kind, g0, g1, g2)
						)
					end
					table.insert(
						lines,
						string.format(
							"%d fps: within 0.15 %d -> %d -> %d of %d; %s",
							fps,
							within0,
							within1,
							within2,
							#balls,
							table.concat(parts, ", ")
						)
					)
				end
				-- R-220: the gaps are the same at every rate (the body layer's hips rate-limit from the wanted shift, not
				-- the given-way one): |g(144) - g(60)| and |g(30) - g(60)| <= 0.10 on every ball, every pipeline (A-214: the
				-- tilt's share is exact in time, tiltLand, so the tilted pipelines hold it too)
				-- A-214: asserted on what BodyAnimator can run (g0 / g1, TiltSide 0 or 12 with lever 1 (always on with Rigid 1));
				-- the comparison-only pipelines (TiltSide 0 / 12 without lever 1, PelvisRoll 12 (built at 0)) are printed
				local runs = { [1] = true, [2] = true, [5] = true, [6] = true }
				local worst, worstCmp = 0, 0
				for name, byFps in at do
					for k = 1, 7 do
						for _, fps in { 30, 144 } do
							local d = math.abs(byFps[fps][k] - byFps[60][k])
							if runs[k] then
								worst = math.max(worst, d)
								expect.truthy(d <= 0.10, `{name} pipeline {k}: {fps} vs 60 fps {d}`)
							else
								worstCmp = math.max(worstCmp, d)
							end
						end
					end
				end
				-- A-216 item 2 (Q-176): OneStepClose 1 on the one-step balls, printed next to today's built path (OneStepClose 0;
				-- A-216's target: each ball's lean number (Q-165) + 0.10). A-228's bars: the lean + 0.10 target on the low /
				-- waist balls only (right-waist accepted <= 0.80: the old lean reached it by the side lunge the step-close replaces);
				-- a high ball is never wider than OneStepClose 0's built gap; the cross-rate bound on every ball (A-229: FrameCap
				-- is 720 deg/s at every fps, so the high balls' 30 fps arms reach the platform as at 60; was printed, Q-177)
				local osc = {}
				P1.OneStepClose = 1
				for _, ball in balls do
					local ad = math.abs(ball[2] :: number)
					if ad > P1.NoStep and ad <= P1.OneStep then
						local row = {}
						local name = ball[1] :: string
						local high = (ball[3] :: number) > 1
						local built: { [number]: number } = {}
						for _, fps in FPS do
							local g1 = run(ball, fps, true)
							local g4 = run(ball, fps, true, true, { side = 12, lever = true })
							built[fps] = g4
							local old = at[name][fps]
							if high then
								expect.truthy(
									g4 <= old[6] + 1e-3,
									`{name} @ {fps}: OneStepClose 1 never wider than 0 ({old[6]} -> {g4})`
								)
							elseif name == "right-waist" then
								expect.truthy(g4 <= 0.80, `{name} @ {fps}: built gap {g4} <= 0.80 (A-228)`)
							else
								expect.truthy(
									g4 <= old[2] + 0.10 + 1e-3,
									`{name} @ {fps}: built {g4} <= lean {old[2]} + 0.10`
								)
							end
							table.insert(
								row,
								string.format(
									"%d fps lean %.2f built %.2f (OneStepClose 0: %.2f)",
									fps,
									g1,
									g4,
									at[ball[1] :: string][fps][6]
								)
							)
						end
						for _, fps in { 30, 144 } do
							local d = math.abs(built[fps] - built[60])
							table.insert(row, string.format("%d vs 60 %.3f", fps, d))
							expect.truthy(d <= 0.10, `{name} OneStepClose 1: {fps} vs 60 fps {d}`)
						end
						table.insert(osc, `  {ball[1]}: ` .. table.concat(row, " | "))
					end
				end
				P1.OneStepClose = 0
				print(
					"[A-216] row 62, OneStepClose 1 (one-step balls; contact gap):\n"
						.. table.concat(osc, "\n")
				)
				print(
					string.format(
						"[A-214] row 62: comparison-only pipelines, worst cross-rate difference %.4f",
						worstCmp
					)
				)
				print(
					string.format(
						"[R-220] row 62: worst cross-rate gap difference %.4f (bound 0.10); plans:",
						worst
					)
						.. "\n"
						.. table.concat(plans, "\n")
				)
				print(
					"[A-214] row 62 (60 fps contact gap; T = TiltSide, L = lever 1 (hips over the feet), P = lever 2 (PelvisRoll)):\n"
						.. table.concat(a214, "\n")
				)
				print(
					"[T-208 A2] row 62 (gap without -> with the footwork -> the Rigid 1 path now, A-214):\n"
						.. table.concat(lines, "\n")
				)
				-- the wiring
				local ba = fs.readFile("src/client/Controllers/BodyAnimator.luau")
				local function has(needle: string, msg: string)
					expect.truthy(string.find(ba, needle, 1, true) ~= nil, msg)
				end
				has("and f.fwT0 == path.t", "a plan starts drawing on its own first frame only")
				has("ReceiveContact.footLayer(pose, at, rigidLegs() :: any, base, rcP)", "the foot layer")
				has(
					"rcBodyLayer(st, pose, bodyW, dt, rcP, feetBase)",
					"the body layer plants from the moved ankles"
				)
				has("ReceiveContact.backFrom(feet.fw, holdEnd - feet.t0)", "the step back after the hold")
				has("ReceiveContact.footworkAt(feet.fw, tp, backAt, back)", "back steps at backStep")
				has('"rcFeet", --', "rcFeet is checkpointed")
				local fl = string.find(ba, "ReceiveContact.footLayer(", 1, true) :: number
				local bl =
					string.find(ba, "rcBodyLayer(st, pose, bodyW, dt, rcP, feetBase)", 1, true) :: number
				expect.truthy(fl < bl, "the feet before the body layer")
				local list = fs.readFile("src/shared/TuneList.luau")
				expect.truthy(
					string.find(list, '"Anim.ReceiveContact.CatchUp"', 1, true) ~= nil,
					"CatchUp listed"
				)
				expect.near(
					Config.Anim.ReceiveContact.CatchUp,
					0.35,
					1e-12,
					"CatchUp 0.35 (the addendum's catch-up)"
				)
			end
		)
	end
end
