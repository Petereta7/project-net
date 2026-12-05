# G — Responsiveness: input → feedback (Project NET @ b11817d)

**Legend:** [V] = verified in a source or in our code. [U] = unverified or estimated. f = one frame at 60 fps (16.7 ms).

## 1. Principles and thresholds

- **Under ~100 ms reads as "I did that."** Swink: the game's half of the correction cycle must finish under 100 ms; "the immediacy of result" is the feeling of control ([England's review](https://lizengland.com/blog/review-game-feel-by-steve-swink/); [Swink](https://www.gamedeveloper.com/design/principles-of-virtual-sensation); [Wikipedia](https://en.wikipedia.org/wiki/Game_feel)) [V]. Model Human Processor: perceive ≈100, decide ≈70, act ≈70, cycle ≈240 ms ([Morris](https://www.pocketgamer.biz/best-of-british-stephen-morris-considers-the-split-second-timings-needed-for-intuitive-controls)) [V].
- **The budget is shared.** Display, GPU and OS take about 2–4 f [U]. That leaves our code **0–1 f** to the first visible change. Players notice button-to-screen delays below 100 ms, some near 50 ms (Raaen & Eg 2015; the fetch was blocked) [U].
- **Avatar games are the most sensitive.** First-person precision drops ~35 % at 100 ms, while third-person avatar games hold up to ~500 ms ([Claypool, CACM 2006](https://cacmb4.acm.org/magazines/2006/11/5798-latency-and-player-actions-in-online-games)) [V]. So the **local** response should meet the strict first-person bar, and the **server** confirmation can be held to the tolerant third-person one.
- **Feedback must not lead the picture.** Audio more than 45 ms early, or more than 125 ms late, is detectable ([ITU-R BT.1359, via Wikipedia](https://en.wikipedia.org/wiki/Audio-to-video_synchronization)) [V]. Our spike thump leads the hand by ~80 ms (§2).
- **Predict everything and correct gently.**
  - Valve ([Bernier](https://developer.valvesoftware.com/wiki/Latency_Compensating_Methods_in_Client/Server_In-game_Protocol_Design_and_Optimization)) [V]: effects play only on a command's first run; unsmoothed corrections are "a very perceptible shift"; QuakeWorld capped extrapolation at 100 ms.
  - Overwatch ([Ford GDC 2017, summary](https://edgegap.com/blog/game-backend-deep-dive-overwatch-2016-netcode-architecture-rollback); [Vault](https://gdcvault.com/play/1024001)) [V via the summary]: predicts movement, abilities, even rockets ("It feels really good"); rolls back on a mismatch; judges hits from the shooter's frame; stops predicting hits above ~220 ms RTT.
  - Rocket League: the client extrapolates the ball and the cars and smooths the corrections. "The server never re-simulates" ([Psyonix_Cone](https://devtrackers.gg/rocket-league/p/bb42f194-rocket-league-netcode-question-is-your-local-client-constantly-extrapolating-the-ball-other-players); [GDC 2018](https://www.gdcvault.com/play/1024972/)) [V].
- **Fighting games:** rollbacks show as "visual popping" and cut-off sounds; 6-f rollbacks are felt, 1 f lost per 10 s is "unnoticeable" ([Infil](https://words.infil.net/w02-netcode-p5.html)) [V]. Buffers: Smash Ultimate 9 f, Celeste 0.1 s (`ANIMATION_AND_FEEL.md` §10) [V]; SF6 / Strive ~3–5 f [U].
- **Juice is acknowledgement.** Tweening, squash, particles, shake and sound on every event ([Juice It or Lose It, GDC Europe 2012](https://gdcvault.com/play/1016487/Juice-It-or-Lose)) [V]. Our rule: **every press gets a visible and audible "heard you" on its own frame, even when the outcome comes later.**

**Roblox frame pipeline.**
- Input is processed at frame start and again after Heartbeat; PreRender runs after simulation ([Roblox](https://devforum.roblox.com/t/update-to-input-processing/2232983); [thread](https://devforum.roblox.com/t/task-scheduler-question-why-is-rendering-not-happening-first-in-microprofiler/4221875)) [V, details debated]. Model [U]: `input₁ → PreAnimation → PreSimulation (Motor6D.Transform) → physics → Heartbeat → input₂ → PreRender/BindToRenderStep → render → replication send`.
- So a ball placed in PreRender shows on **the same frame**; a BodyAnimator pose (PreSimulation) shows the same frame for input₁ and the **next** for input₂ (+0.5 f average); confirmation takes RTT + 0–2 f.
- "PreSimulation is the last Luau event fired before Motor6D.Transform is applied" ([Task scheduler](https://create.roblox.com/docs/performance-optimization/microprofiler/task-scheduler)) [V]. BodyAnimator already writes there.

## 2. Per-action trace of our build (from the code; engine and display time excluded)

The press path is synchronous: `InputBegan` → `InputController.Changed` → `InputLogic.onEvent` → `applyEffects`. There are no `task.wait` or `task.defer` calls on it; the only `defer`s are on respawn and unfreeze [V]. The `stepBuffers` binding (`Camera+2`) runs **after** BallRenderer draws (`Camera+1`) [V].

| Action | First visual | First sound | Confirm | Correction | Bottleneck |
|---|---|---|---|---|---|
| **Receive** (RMB stance; LMB hold, release) | Stance hold: f0–1, blend 0.12 s, plus SplitStep. In-box release: predicted ball f0, one-shot f0–1, but the platform reaches `ReceiveContact` at **0.12 s (7 f after the ball left)**. | Thump + puff f0 | RTT + 0–2 f. The T-165 grade rides on the echo, but **nothing shows it**. | **Every receive below full charge mismatches.** The server adds a yaw of ±22°·(1−charge) (`TouchService.luau:671`); the client predicts 0. Smoothstep over `ReconcileTime` 0.1 s. Estimate: ~2 studs sideways at 150 ms RTT; landing up to ~20 studs off [U]. | **An early release (0.5 s buffer) shows and plays nothing.** The fire comes from `stepBuffers`, so the ball is drawn **+1 f** late. A whiff appears only in the practice readout. |
| **Set** (F/R hold, release) | SetReady hold f0–1, kept while armed (the press is acknowledged). Extend key at **0.12 s**. | Thump at the fire | RTT + 0–2 f | No random error; small power or root drift [U] | A buffered fire is drawn +1 f late. `Set.BufferTime` is still 0.1 (T-179 is not landed). |
| **Spike** (LMB in air, release) | Cocking from the charge-start clock (0.13 s blend). **The swing starts at release, f0–1.** The hand reaches contact at ~0.081 s (5 f). | Thump + camera kick at the request, f0: **~80 ms ahead of the hand** | RTT + 0–2 f | Small [U]. A server-resolved block reveals over 0.3 s. | **A buffered spike swings at release, but the ball arrives later.** With a 0.5 s window, the arm finishes before contact. |
| **Block** (RMB in air at net) | Hold pose f0–1 (0.12 s) | Thump at entry | RTT + 0–2 f | `BlockReveal` 0.3 s | The automatic fire is drawn +1 f late. |
| **Dive** (Q) | `tryDive` runs in the handler: velocity, facing and HipHeight are set on the press frame (f0–1). | Only on a touch | A refusal arrives RTT later. | The lunge stops mid-dive. | **When stamina is too low, it only prints.** The dive commits the player for 0.35 + 0.8 s. |
| **Jump** (Space hold, release) | Dip hold + charge bar f0. Release calls `ChangeState(Jumping)` in the handler: f0–1. | None | RootReport | Rare | Take-off is on release by design, so a tap's delay equals the hold time. |
| **Serve** (LMB toss, LMB hit) | `PredictToss` f0. Punch key at **0.033 s (2 f)**: our best sync (A-044). | Thump f0 | RTT + 0–2 f | Toss blend 0.1 s | A buffered hit is drawn +1 f late. |

Also: the charge bar appears on f0; the stamina bar eases at 12/s (63 % in 83 ms), so spending reads soft; speeds are set in Heartbeat (≤1 f) and FaceCamera turns every RenderStep (0 f).
- A **rejection** blends the predicted ball *back* over 0.1 s with no reason shown; `out_of_range`, `not_in_stance` and the others are only printed.

**Waits on the server:** the timing grade and reject reasons (never shown), the receive's true direction, other players' one-shots, a refused dive. Nothing local waits before its first frame. **The real gaps:** no acknowledgement of buffered presses; contact keys 5–7 f after the ball leaves; +1 f on every buffered or automatic fire; one self-made mismatch (the receive error).

## 3. Concrete changes, ranked by how much the player feels them

1. **Acknowledge every press on its own frame.** This becomes critical once T-179's 0.5 s window lands.
   - A `PressAck(kind)` signal triggers, on the press frame, a 2–3 f "commit" micro-pose (platform locks and knees sink / hands load / spike arm holds cocked), a soft tick quieter than the thump, and a charge-bar flash.
   - Keep the armed hold visible until the touch fires or whiffs.
   - **Spike:** on a release outside the sphere, hold the cocked pose. Swing when the ball enters, or into a whiff when the window expires.
2. **Put the contact pose on the contact frame.**
   - Move the Receive contact key to 0.05 s and the Set key to 0.06 s (R3 table, `ANIM_BALL_CONTROL.md` §4).
   - For a spike fired at release, start the one-shot with `offset = contactAt − 1/60`. `startOneShot` already takes `offset`. The hand then meets the ball on f1, and the thump, kick and hit-stop line up.
   - Later, start the anticipation from ArmReach's predicted contact ([FIFA's warp-to-contact](https://gdcvault.com/play/1012342/Animation-Warping-for-Responsiveness-in)).
3. **Draw buffered and automatic fires on their own frame.** Call `BallRenderer:RedrawNow()` after a fire in `stepBuffers`. This saves 16.7 ms on every buffered touch, block and dive, and keeps the R-006 frame order.
4. **Predict the receive error.** Seed `errorDeg` from values both sides know: (UserId, clientTime), or a per-rally seed sent in PlayerState. This removes the 0.1 s swerve on most receives. The risk is that a client could choose its timing to get a good error.
5. **Explain failures in matches, not only in practice.**
   - **Whiff:** a swish plus "EARLY" or "LATE 40 ms" at the crosshair (`TouchReadout.lateBy` exists).
   - **Rejected touch:** a fizzle puff plus a reason word.
   - **Dive or jump short on stamina:** pulse the stamina bar red.
   - Ship T-165 part 2. Also predict the grade at fire time with `TouchMath.timingGrade` on the drawn sweep, show it on f0, and let the server's answer correct it.
6. **Shorten the blend-in for holds the player starts** (Stance, SetReady, Block, dip): 0.06–0.08 s with an ease-out, or T-163's inertialization. Keep 0.12–0.15 s for blend-outs.
7. **Correct without a kink in velocity:** for direction errors, decay a position offset (R-072 `offsetAt`) over ≤100 ms.
8. **Stamina bar:** drop it instantly on a predicted spend and ease only during regen.
9. **Keep movement instant** and add weight through animation (lean, foot plant), never through root acceleration.

## 4. Who decides

| Change | Kind | Decider |
|---|---|---|
| 1, 2, 5 (UI), 6, 8, 9 | Presentation only; the hash is unchanged | Coder, through an Architect task |
| 3 (redraw after a fire) | Client netcode plumbing (R-006 order) | **Architect** |
| 4 (seeded receive error) | **Gameplay + netcode** (randomness, cheating) | **Architect + human** |
| 5 (client-predicted grade) | Feedback, but a second source of truth | **Architect** |
| 7 (`ReconcileTime`, the correction curve) | Netcode rendering | **Architect** |
| Buffer and grace sizes (T-179, LateGrace, PressCarry, LandBuffer), the dive commitment, take-off on release | **Gameplay** | **Human** (T-179 is decided) |

## 5. Measurement plan

**In Studio.** Add a Studio-only `LatencyProbe` next to `PerfProbeController` (`NetDebugClient`).
- Stamp `os.clock()` in an `InputBegan` hook; per action log frames and ms to: the first changed joint Transform, the first drawn ball CFrame off the pre-press path, `Sound:Play`, the first HUD change, the echo's `requestTime`, the reconcile start/end/studs, the reject reason.
- Use **real** keys. `InputInject` skips `UserInputService`, so it can't show which input pass a press landed in.
- Test at 0, 50, 100 and 150 ms with Studio's Incoming Replication Lag [U: the setting's name].
- Use the MicroProfiler (Ctrl+F6) to check each handler's phase.

**Photon.** Film the keyboard and the screen with a 240 fps phone camera. Record 20 presses per action and report the median and p90 from key-down to the first changed pixel. Use LDAT or Reflex if you have one. Target: median ≤ 4 f at 60 Hz, with our code ≤ 1 f of that.

**In the sim.** Add `Responsiveness.spec` beside `InputWindows.spec`, stepping frame by frame through InputLogic and the pure parts:

| Row | Check | Today |
|---|---|---|
| R1 | In-box release → PoseEvent + Predict + feedback on the same frame | |
| R2 | Early release → `PressAck` on its frame | **fails** |
| R3 | Buffered fire → ball drawn on the fire frame | **fails, +1 f** |
| R4 | Receive and Set contact keys ≤ 0.06 s; in-sphere spike hand at contact ≤ 1 f | |
| R5 | Sound within 45 ms of the visual contact | **spike fails, ~80 ms** |
| R6 | A whiff in a match gives a player cue | **fails** |
| R7 | A dive refused for stamina gives a cue | **fails** |
| R8 | Report the receive reconcile size for charge 0..1 at RTT 0.1 and 0.2 s | 0 after change 4 |
| R9 | The stamina fill equals the predicted value on the spend frame | |

Each row gets a mutation.

**`match_report` columns:** reconcile count and studs by kind; rejection rate by reason; whiffs early/late; share of buffered fires (T-179 window use).

**Check first [U]:** Roblox's desktop phase order today; `Sound:Play` output latency; the real rejection rate; the receive correction sizes (estimated).
