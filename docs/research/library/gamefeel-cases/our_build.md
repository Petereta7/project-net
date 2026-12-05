# Project NET: contact feedback, built vs planned (audit at a9e43ef, 2026-12-05)

Read-only audit of `/home/claude/project-net`. Paths are repo-relative. Config line numbers are for `src/shared/Config.luau`.
Status words: **BUILT** (wired and running in the client), **MATH ONLY** (pure function and Config exist, but no view calls them),
**PLANNED (T-xxx)** (an open task), **NONE** (nothing exists and nothing is planned).

## 0. How the touch kinds map (this matters for every cell below)

- Wire touch kinds: `Serve | Receive | Set | Spike | Feint | Block | Dive` (`src/shared/Types.luau:8`). `Toss` and `JumpToss` are not contacts.
- **Back set** is a `Set` touch. Only the body differs: `BodyAnimator.luau:1749-1752` picks the `BackSet` one-shot when v0 points behind the facing.
- **Dig** is not a kind. It is a `Receive` with a fast incoming ball. Today nothing distinguishes it; T-198 and the math tiers do.
- **Dive** is its own kind (`Dive`). It fires automatically when the ball enters the dive box (`ActionController.luau:962-1005`).
- **Jump serve** is a `Spike` or `Feint` touch on your own `JumpToss` (`TouchService.luau:1131`). So it gets **everything the spike gets**: SpikeFx, trail, hit-stop, camera kick, the Spike grade, and the Spike body keys (T-184 plans ServePunch keys instead).
- **Float serve** is the `Serve` kind.
- **Block** fires automatically when the ball enters the active block box (`ActionController.luau:933-959`). It has no press, so no PressAck and no grade.

## 1. Matrix: contact × layer

### 1a. Animation (anticipation → contact pose/timing → hold → follow-through → landing)

| Contact | Anticipation / wind-up | Contact pose + timing | Recoil / follow-through | Press ack micro-pose | Landing |
|---|---|---|---|---|---|
| **Spike** | **BUILT:** SpikeCharge hold, Airborne → SpikeCocked × charge (`BodyAnimator.luau:14`). `SpikeCockBlend` 0.13 (1536); `SpikeWindupFirst` 0.65 by 0.13 s, full by `SpikeWindupTime` 0.5 s (1554-1555). An armed early release holds cocked until the ball enters (PressAck.spikeOnRelease / armedSpikePose, `PressAck.luau:44-57`). Remote players: NetPose at 10 Hz (`NetSendInterval` 0.1, 1575). **PLANNED:** T-184 `SpikeWindupFirstArm` 0.9 (the cock shows by ~0.13 s), RightShoulder roll 125, Waist roll −12; T-183 remote swings start from the SpikeCocked key. The human picked "no minimum wind-up" (spikes stay instant). | **BUILT:** OneShots.Spike (2594-2652), `SpikeAction` key at t 0.1, hitting arm × `SpikeArmSpeed` 2.5 (1550) with scaled delays → the hand reaches contact at ~0.081 s (`HitStop.contactAt`, `HitStop.luau:40`). T-187 item 5: on the touch send, the swing jumps so the hand meets the ball `SpikeContactLead` 1/120 s later (1510; `HitStop.contactShift` :120; `BodyAnimator.luau:2236-2256`). ArmReach IK toward the drawn ball (Lead 0.1, Release 0.15, Lean 10; 1634-1659). **PLANNED:** T-184 contact pose Waist roll +15, Root pitch −12, off arm roll 25. | **BUILT:** SpikeScrunch 0.17 → SpikeTuckHold 0.37 → SpikeFollow 0.5 → hold 0.6 (`SpikeScrunch` dial 1, 1542), FitToAir (R-034, `SpikeLandMargin` 0.04, `SpikeFitMinScale` 0.45). **PLANNED:** T-169.2 automatic smears on fast limbs; T-170 hand-drawn smear sheets. | **BUILT:** `Anim.PressAck.Poses.Spike` (1532): Waist yaw −4, RShoulder −6, RElbow +8, envelope (1 − t/0.05)² (`PressAck.weight`; `BodyAnimator.luau:1109-1124`), own player only. | **BUILT (T-181):** Landing one-shot (2534): key 0.08, QuadInOut recovery to 0.35; pose Hips 70 / Knees −75 / Root −0.5 (1994-2003); depth × `LandScale` {RefVy 73, Min 0.4, Max 1.3, **SpikeMul 1.25**} (1561; `BodyAnimator.luau:1283-1298`). **PLANNED:** spike landing "slow sink, SPIKED-like" ~0.4 s to the low point (human pick `spike-landing` → T-184 via T-192); T-163 landing springs. |
| **Feint** | **BUILT:** the same SpikeCharge hold, and the PressAck Feint pose (1533: Waist −2, RShoulder −4, RElbow +5). | **BUILT:** OneShots.Feint (2653-2663): contact key **0.20** (late), wrist flick Ends 0.2. No Cocking/Slerp. **PLANNED:** T-184 moves the contact to **0.10** and adds Cocking + Slerp (today the hand trails the ball by 2–4 studs and there is a 15° pop). | **BUILT:** to hold at 0.4. | BUILT (above) | as Spike (`lastSpikeAt` counts a feint, so SpikeMul applies too) |
| **Receive / dig** | **BUILT:** Stance hold + `StanceCharge` × charge (1853: shoulders −10, elbows −10). `PlayerHoldBlendIn` 0.07 (1504), additive SplitStep 0.12 s (2583). **PLANNED:** T-164 receive wind-up grows with the charge; T-185 bump platform (shoulders 53/−30/−20, hands 1.14 apart); split step 0.2 s. | **BUILT:** OneShots.Receive (2475-2488): ReceiveContact at **0.12** (7 frames after the ball left), Ends 0.12, PinFeet (T-181 part 3, `FootPin.Reach` 0.99). ArmReach on. **PLANNED:** T-185/T-198 contact key **0.05**, held to 0.10, closed platform. | **BUILT:** ReceiveEnd 0.3 → hold 0.5. No recoil. **PLANNED: T-198** recoil layer × `ReceiveRecoil.weight(incoming)` (0 below 50 studs/s, 1 at ≥ 90): shoulders +30° back, trunk −10°, Root back 0.2 / down 0.1, knees +12°, peak ~0.06 s, recovered by 0.3 s, feet pinned, seen by every viewer. Also T-164 recoil and T-183 ReceiveEnd Root push (0, 0.05, −0.3). | **BUILT:** PressAck Receive (1518-1524): Root −0.08, shoulders −4, elbows −6, hips +5, knees −7. | n/a (grounded) |
| **Dive** (dig on the floor) | **BUILT:** the press sets velocity/HipHeight on the press frame; the Dive hold timeline lunge → push-off → kick (DivePhases 1801, DiveLags 1816; `BodyAnimator.luau:703-829`). | **BUILT:** the DiveContact key inside the timeline (pose 2240). No contact one-shot. **PLANNED:** T-186 `ContactHold` key, reach 175, a straighter kick, DiveLags visible at 30 fps; T-183 DiveContact RightHip −25. | **BUILT:** DiveLand → slide → kick peak → recovery (2257-2349). **PLANNED:** T-186 `RecoverTime` 0.4. | **NONE:** no PressAck for a dive (`PressAck.kindOf` has no Dive). | the dive timeline itself |
| **Block** | **BUILT:** BlockReady/Block holds, BlockTakeoff (2547). **PLANNED:** T-186 apex lean + pike (Root −9, Hips +12, Knees −12, Wrists 20), `BlockReadyArmFloor` 0.6; T-183 Shoulders roll 18. | **BUILT:** additive BlockPress (2573-2582): to the press key at 0.06, back by 0.16 (pose 2166: shoulders +155→+145, wrists +15→+25). ArmReach Block mode. | **PLANNED:** T-186 press 40 % harder plus a recoil (Duration 0.22) and a new `BlockFall` layer (today ~20 frames in the air are frozen). | **NONE** (an automatic fire, no press) | **BUILT:** BlockLanding (2561), arms tucked, LandScale. |
| **Set** | **BUILT:** SetReady hold (blend-in 0.07), PressAck Set (1525-1530: elbows +8, wrists −10, hips +3, knees −4). **PLANNED:** T-164 set wind-up × charge; T-185 SetReady shoulders (130, 35, −60), elbows 80 (hands above the forehead). | **BUILT:** OneShots.Set (2489-2502): SetExtend at **0.12**, Ends 0.12, PinFeet. **PLANNED:** T-185 extend key **0.06**. | **BUILT:** SetFollow 0.3 → hold 0.55. | BUILT (above) | n/a (a jump set uses the generic Landing) |
| **Back set** | as Set | **BUILT:** OneShots.BackSet (2503-2516): BackSetExtend at 0.12 and held to 0.3 (pose 1922). **PLANNED:** T-185 0.06; T-183 BackSetExtend Neck 35, Waist 15 (after the T-181 foot pin, for Balance). | to hold 0.55 | as Set | n/a |
| **Serve (float)** | **BUILT:** ServeHold (ball on the palm, `ServeCarry`); ServeToss one-shot release 0.1 (2666-2682). **PLANNED:** none specific. | **BUILT:** OneShots.Serve (2688-2703): ServePunch at **0.033** (2 frames; the best-synced contact), PinFeet. | **BUILT:** ServeFollow 0.183 → hold 0.533. **PLANNED:** T-185 `ServeStop` key holds the "high five". | **BUILT (partial):** PressAck kind "Serve" fires the tick and the flash, but `Anim.PressAck.Poses` has **no Serve entry**, so there is no micro-pose. | n/a |
| **Serve (jump)** | JumpServeToss (2706): release 0.08, arms ~150. **PLANNED:** T-184 toss crouch then rise (keep the 0.08 release key). | the Spike keys (above). **PLANNED:** T-184 use ServePunch/ServeFollow instead. | as Spike | as Spike/Feint | as Spike |

Cross-cutting animation, PLANNED: T-163 inertialization instead of the 0.12 s cross-fades, and landing springs; T-169 "on twos" stepped poses (`Anim.Style` StepRate 15, HoldDrift 0.15; PoseStepper exists, not wired, contacts snap) plus automatic smears; T-182 acceleration lean.

### 1b. Hit-stop (body hold; the ball never stops)

| Contact | Today | Planned |
|---|---|---|
| Spike / jump serve | **BUILT:** `Anim.HitStopFrames` **3** at `HitStop.FrameRate` 60 (1623-1627; `Shots = { Spike, BlockPress }`). The hold starts when the hand reaches the contact key (~0.081 s) and is cut by a touchdown. Every viewer sees it on every hitter (`BodyAnimator.luau:602-610, 640-642, 1239-1253`). On your own spike it is armed only once the touch is actually sent, so a whiffed swing never holds (`:2236-2256`). | T-188: tier frames from `impactTier.holdFrames` (perfect 4 / good 3 / late 2) plus a vertical micro-shake (additive). A&F §4: lerp(2, 4, power). **G1 ball-stick** (the human said yes): the drawn ball stays on your own hand for 1–2 frames, then `ReconcileTime` catches it up. Into T-188. |
| Feint | **NONE** (Shots excludes it on purpose: "a soft tip") | none (T-188 rows map Feint → Set rows: 1/1/0; Q-141 is open) |
| Block | **BUILT:** the BlockPress additive holds 3 frames (press key 0.06) | T-188: stuff 3 frames with **both** blocker and hitter holding (`BothHold`), soft 2 |
| Receive / dig | **NONE** | T-188: perfect 1 / good 0 / late 0. **T-198:** 1 frame on a hard receive, 2 at weight 1 |
| Dive | **NONE** | T-186: Dive into `HitStop.Shots`; T-188 hard 2 / soft 1 |
| Set / back set | **NONE** | T-188: perfect 1 / good 1 / late 0 |
| Serve (float) | **NONE** | T-188: float 1 |

The hold frames for every kind already exist as data in `Config.Feedback.Impact.Rows[*].HoldFrames` (1159-1278). That is **MATH ONLY**: nothing reads `impactTier`.

### 1c. VFX

| Contact | Today | Planned |
|---|---|---|
| **Spike / jump serve** | **BUILT (T-194 pass 2, textures uploaded):** `SpikeFx:Impact` (`SpikeFx.luau:226-241`) replaces the puff. Layers (Config 2795-2960): **ChargeLines + ChargeCore** wind-up at the hand from EmitAt −0.4 (own size follows the charge: {1.4, 2.8} and {0.4, 0.9}; **remote fixed 2.1 / 0.65**, R5), cleared at contact; **ImpactCore** t 0, 0.05 s, **OwnOnly + Flash**; at **t 0.03**: **ImpactBurst** (0.3 s, Grid4x4), **ShockRing** (0.27 s), **Sparks** ×5 fanned 55–85° (0.2 s), **FloorRing** (0.3 s). Spike.Life 0.3, BurstScale 1, MaxAlive 15, Pool 3, WindupPool 12. **T-196:** sizes × lerp(0.8, 1.15, contact charge read back from \|v0\|) for every viewer (`FxMath.chargeScale` :137, `contactCharge` :150). Per viewer: DistanceComp clamp(d/12, 1, 2); aligned viewers (within 65° of v_out) get ZOffset −8 and a faster fade. **Trail:** a speed-gated Trail on the drawn ball for 0.6 s after a spike, MinSpeed 25, Width 0.9 → 0, Life 0.15, pink → violet → clear, LightEmission 0.5 (2771-2779; `SpikeFx.luau:381-411`). Palette: core #FFFFFF, inner #FFE0F4, mid #FF5FC8, outer #9B4DFF. | T-188: perfect/good/late rows (size 4/3/2, sparks 8/5/0, white core only on perfect, Star/Ring); own Highlight flash (FlashFill 0.5, 2 frames on perfect); **ball squash/stretch** 1.3/0.88 (needs a mesh ball); warm tint #FFB040 on perfect; T-165 part 2 trail width ∝ speed. |
| **Stillpoint release** (spike-adjacent) | **BUILT (T-196):** `SpikeFx:ReleaseBurst` burst + shock ring × `ReleaseBurstScale` 0.6, spike colours (`StillpointFx.luau:171-176`). Activation: SpCore/SpRipple/SpFloor/SpLines + `GrayTween` 0.15. | — |
| **Feint** | **BUILT:** the generic puff only (the kind is "Feint", so SpikeFx is skipped): white SmoothPlastic sphere 0.8 → 3.0 studs, transparency 0.7 → 1, 0.18 s QuadOut, + 5 smoke particles 0.25 s, **placed behind the ball** along −v_out by ball radius + end radius + 0.1 (`ContactFeedback.luau:71-91`; `FeedbackMath.puffCentre` :112; Config 1088-1117). Puff ×1 (only Spike gets ×1.3). The wind-up lines still showed during the charge. | T-188: Set rows in spike colours (Q-141 open) |
| **Receive / dig** | **BUILT:** the generic puff (as above) | T-188: flat ring on the platform, perfect/good/late 1.6/1.3/1.1 studs, 0.16 s; palette #FFE6CC / #FF9A3C / #D2452A; ball squash 1.05–1.15 by \|v_in\|; perfect ring brightens; "DIG" pop on a perfect dig (UI) |
| **Dive** | **BUILT:** generic puff | T-188: ring + floor **dust**, hard/soft 1.6/1.2, receive palette |
| **Block** | **BUILT:** generic puff | T-188: stuff = flat band + 6 radial streaks, 3.5 studs, **white core**, own Highlight 0.6 for 2 frames; soft = band 2 studs; palette #D8F8FF / #3FD0FF / #1E6BFF; squash 1.25 against the hands' normal |
| **Set / back set** | **BUILT:** generic puff | T-188: soft ring 1.8/1.4/1.2, 4 sparkles on perfect, **mint** palette #DDFFF0 / #3FE0A0 / #129C6A (never gold: the ball is yellow) |
| **Serve (float)** | **BUILT:** generic puff | T-188: float row 1.5 studs ring, no spin cue (that is the floater's fair tell); palette #F2F6FF / #B9C8FF / #7487C8 |

Per-touch colours: **MATH ONLY**. `FeedbackMath.impactTier` (:265) and `impactColors` (:333), `Config.Feedback.Impact` Rows / Speed / Remote 0.6 / Teammate 0.8 / RemoteSparks 0.5 / CullDistance 90 / MinPixels 24 / Palette (1158-1335). Committed in e1bb92a, with no callers. T-188 is the wiring (lane A, after T-196).

### 1d. Camera

| Contact | Today | Planned |
|---|---|---|
| **Spike / jump serve** | **BUILT, own screen only:** `CameraController:Kick(charge)` from `ActionController.fireSpike` (`ActionController.luau:859-863`) → `CameraMath.kick` (:43): rotation only, pitch −1.2° and roll 0.5° × charge, (1 − age/0.12)² (Config 1054-1058). Setting `CameraKick` (default on, 1399). The aim is cast from the unshaken frame at the base FOV (T-187 item 3; `CameraController.luau:308-320, 435`). | T-189 (math done: `CameraMath.shake/shaken/addTrauma/decayTrauma/actionTrauma` :98-164, `fovPunch` :170; `Config.CameraFeel` 1342-1375): trauma SpikeSoft 0.15 below power 0.7, else 0.2 + 0.25p; jump serve × 0.8; FOV +2°·p (Rise 0.04, Fall 0.18, MinPower 0.7, cap 3°). Shake caps: 1.5° pitch/yaw, 0.8° roll, 17 Hz, decay 3/s. **Not wired:** no CameraController code calls shake or fovPunch. |
| **Feint** | **NONE** (fireSpike skips the kick for a feint) | none (actionTrauma returns 0) |
| **Receive / dig** | **NONE** | T-189 trauma 0.1 soft → 0.3 hard (linear over incoming 50–90). T-188/T-198: a kick ≤ 0.5° on your own hard (perfect) receive. Research §3: kick 0.3° soft / 0.6° dig, back along the incoming ball. |
| **Dive** | **NONE** | T-189 trauma 0.15 on the floor hit; research: a 0.5° pitch dip |
| **Block** | **NONE** | T-189 trauma 0.15 touch / 0.35 stuff; T-188 kick 0.8° up on your own stuff |
| **Set / back set** | **NONE** | none (by design) |
| **Serve (float)** | **NONE** | none (by design) |
| Not your touch | **NONE** | T-189: KillNear 0.2 within 8 studs (human: "lighter when a big spike lands within ~15 studs"); PassBy 0.1 within 6 studs of an opponent's spike |

Shake setting: **PLANNED** (T-189). A Screen-shake slider replaces `CameraKick`, the human's default is "subtle and ON" (own spikes, blocks, hard digs), with ReducedMotion defaults. There are no CameraController* files besides `CameraController.luau`.

### 1e. Sound

All touch sounds share **one built-in sample**, `rbxasset://sounds/action_jump_land.mp3` (`ContactFeedback.luau:31`). It plays positionally in a 6-voice pool, InverseTapered 10–150 studs, × `SoundVolume` (default 0.8). `touchNow` calls `FeedbackMath.touchSound(kind, master())` **with no power, incoming, grade or jitter** (`ContactFeedback.luau:133`), so the T-189 tiers (Config 1130-1151) are **MATH ONLY**.

| Contact | Today: thump (Vol / Pitch, Config 1064-1072) | Press tick | Callout sounds | Planned |
|---|---|---|---|---|
| Spike / jump serve | 0.9 / 0.85 | on an **armed** release only: thump × 0.3 vol, × 1.8 pitch (`PressTickScale/Pitch` 1094-1095; `FeedbackMath.pressTick` :84; `ActionController.luau:821-834`). A fired release already has its thump. | grade blip (`volume_slider.ogg`, vol 0.3, pitch perfect 1.6 / good 1.25 / early-late 0.9); whiff swish (`action_jump.mp3` 0.35 @ 1.6); reject fizzle (`volume_slider.ogg` 0.5 @ 0.55) (Config 1097-1107; `ContactFeedback.luau:173-186`) | T-189: power tier (Soft 0.6 → Heavy 1.0, −2 st at p = 1, HeavyPower 0.7), ±0.5 st jitter; layered crack + pop + sub-thump (own only, non-positional) + air-whoosh tail; wind-up whoosh 0.9 → 1.2 playback and 0.1 → 0.35 volume with charge, "ready" tick at full; threat mix (+2 dB for an incoming crack). Assets: synth placeholders now (human decision), from the game-sfx skill. |
| Feint | 0.4 / 1.2 | armed tick | grade / whiff / reject | "soft tap" |
| Receive / dig | 0.6 / 1.0 | armed tick | grade / whiff / reject | **T-198:** wire `touchSound(kind, master, power, incoming)`; tiered samples soft < 50 / firm 50–90 / hard ≥ 90 with 3 takes each, no-repeat, ±0.5 st. The files are in `docs/art/sfx/receive/*.ogg` (check_sfx PASS, reel `reel_receive_tiers.ogg`) and **not uploaded yet**. Incoming tier: −3 st, +3 dB at ≥ 90. |
| Dive | 0.6 / 1.0 | none (no press) | reject only ("DIVE OVER", "DIVE USED") | Incoming tier (as Receive); forearm pop + cloth scuff + body thud on landing |
| Block | 0.8 / 0.9 | none | reject only | double hand slap "thup-thup", net rattle, crowd "oh" on a stuff |
| Set / back set | 0.5 / 1.15 | armed tick | grade / whiff / reject | `Tiers.Grade.Set.perfect` +2 st (math only); fingertip pat + high tick |
| Serve (float) | **0.7 / 1.06** (T-187 item 1; it used to be silent) | tick + flash (TryServe) | no grade (`TouchCallout.gradeKind` → nil); reject | toss whoosh; a clean flat pop at +1 st |

Also built: the floor bounce (volume by impact speed, Bounce 1073-1078), the net/tape thump (0.5 @ 0.75), and an optional recharge breath (no id set). **NONE:** SoundGroups, ducking, crowd, whistle, ambience, pass-by whoosh, and an Audio tab with separate sliders (all T-189).

### 1f. UI

| Contact | Today | Planned |
|---|---|---|
| Spike / Feint / jump serve | **BUILT:** the charge bar (ChargeColour; at full charge ChargeFullColour + a 2 px white stroke); **press flash** white → fill over `HUD.PressFlashTime` 0.12 s on the press frame (`HUDController.luau:309-315, 343-349`); **TouchCallout** grade line PERFECT (green 120,255,170) / GOOD (white) / EARLY-LATE (orange 255,180,90), predicted on the fire frame and corrected by the server's echo (`TouchCallout.luau:119-201`); whiff "EARLY" / "LATE 40 ms" (yellow); reject reason (red). Pop 1.35 → 1 over 0.08 s, life 0.8 s, fade 0.25, at Y 0.72 of the screen (Config 1006-1027). Setting `TouchCallouts`. Stamina: instant drop on a predicted spend, a red pulse below SpikeCost (LowPulseRate 2 Hz), red background flash on a weakened touch (WeakFlashTime 0.3). | Research §6.9: a symbol per grade (not colour alone, R8). §6.10: edge vignette pulse (α 0.25, 0.15 s) on a perfect power spike (behind Flash). Optional anime ImpactFrames (off by default). |
| Receive / Set / back set | **BUILT:** the same charge bar, press flash, grade, whiff and reject (gradeKind Receive / Set; BackSet → Set) | "DIG" pop on a perfect dig (research §3) |
| Block / Dive | reject reasons only; no grade, no press flash | "BLOCK" pop on a stuff (research §3) |
| Serve (float) | press flash only if the bar is up (the serve has no charge); no grade | none |

## 2. Constraints that limit the options

**Rules in the code and docs**
1. **Cosmetic only, hash unchanged.** Every feedback layer is client render only. The ball, the sim, the hitboxes and the server are untouched (GAMEFEEL_IMPACT_VFX R6; GAMEFEEL_CAMERA §1.1, §5). **No global slow motion** on contact, ever (G3). Slow motion is allowed only in the replay, as an optional kill-cam.
2. **R5, no hidden information.** Before contact, nothing may show power or aim. The wind-up is fixed at RemoteSize 2.1 for opponents; only the hitter's own screen grows with charge (`FxMath.sizeScale` :171). The timing grade goes to the toucher only (never broadcast; G2 = no). Remote tiers come from the public ball speed only. After contact, scaling by charge or speed is fine (T-196, T-198) because the ball speed already shows it.
3. **The ball is never covered.** No effect may sit in front of the ball after t = 0.05 (R1). The puff and the bursts go behind it along −v_out (`PuffBehindGap` 0.1; burst at EmitAt 0.03 with an offset back). Aligned viewers get `AlignedZOffset` −8. A squash must keep the ball's volume.
4. **Screen-space effects are your own only** (R2): the core flash, Highlight, kick, shake and vignette. Remote effects are smaller (R3: ×0.6, teammate ×0.8, half the sparks, no white or flash). Distance (R4): cull past 90 studs, at least 24 px at 1080p.
5. **The aim never moves.** Kick, shake and FOV punch change only the rendered camera. `GetAim` uses the unshaken frame at the base FOV (T-187 item 3; CameraMath.shaken).
6. **Comfort caps** (GAMEFEEL_CAMERA §4, in Config.CameraFeel). Shake is rotation only, ≤ 1.5° pitch/yaw and ≤ 0.8° roll, 15–20 Hz, decay ≥ 3/s. FOV ≤ 3° and ≤ 0.25 s. Never camera translation, bob, motion blur, chromatic aberration or a **full-screen white flash**. Pulses stay on the edges, ≤ 20 % of the screen, α ≤ 0.25, never saturated red. R7: ≤ 0.3 s (pass 2 allows ≤ 0.35), peaking early, with at most one screen-space effect at a time. R8: tiers must differ by more than colour.
7. **Flash.** `FlashEffects` defaults to **true** (1396). It gates only the small own-screen white cores (ImpactCore and SpCore, 0.8 % of the screen, 3 frames). The human's pick `impact-frames` ("anime white impact flashes … **off by default (option)**") applies to *full-screen* impact frames, which are not built (`SPIKE_STILLPOINT_VFX.md` §2 Budget). Anything new that flashes must default off or sit behind this toggle.
8. **Settings in place** (Config 1394-1399): `ContactEffect` (the puff), `ImpactEffects` (all spike/Stillpoint pass 2; off = nothing, and other touches keep the puff), `FlashEffects`, `TouchCallouts`, `SoundVolume` 0.8, `CameraKick`. Planned: a Screen-shake slider replacing CameraKick, ReducedMotion defaults, an Audio tab split, ImpactEffects Full / Reduced / Off.
9. **Mobile budget** (GAMEFEEL_IMPACT_VFX §5). Instances per touch: 0 (everything pooled at Init, `:Emit` only). ≤ 10 particles per touch and ≤ 40 alive (the spike is capped at 15 alive, ~13 at peak). ≤ 2 flipbook sheets: pass 2 uses 3, already one over. 1 Trail. 1 Highlight (toggle properties, never add or remove). No new post effects. VFX CPU ≤ 0.3 ms p95: T-194 measured up to 0.49 ms in Studio, and the low-end phone PerfProbe is still owed. At `SavedQualityLevel` ≤ 3 only the core + burst play. Flipbooks drop on low-memory clients, with the puff as the fallback.
10. **Colour language.** The ball is yellow, so no gold or yellow effects (that is why the spike is pink/violet and the set mint). Per-touch palettes were set by the human (Config 1303-1334).
11. **Assets.** Own or licensed only (never ripped, nothing copied from SPIKED). Sounds are synth placeholders now and real ones only after the human's A/B listening. Uploads go through Studio MCP `open_cloud_invoke` from the approved `docs/art` folder (T-178).
12. **Sync.** Audio may not lead the visual contact by more than ~45 ms (ITU-R BT.1359). Fixed for the spike by T-187 item 5. The receive and set contact keys still land 0.12 s late (T-185).

**The human's DECIDED picks** (coord/HUMAN.md 615-654)
- `spike-min-windup` → **No, keep instant.** No gameplay wind-up minimum. The remote tell comes from T-183's "start the remote swing from SpikeCocked".
- `ball-stick` → **Yes.** The ball sticks to your own hand 1–2 frames on your own spike (T-188/G1). Note: `GAMEFEEL_CAMERA_AUDIO_HAPTICS.md` §5 still says "No sticking the drawn ball"; the human's pick overrides it.
- `impact-frames` → **Off by default (option).**
- `spike-impact-scale` → **Yes, scale with charge** (built, T-196). `stillpoint-release-burst` → **Yes** (built, T-196).
- VFX for the other touches → **own colour per action**, smaller layered effects scaled to the touch; set is mint, not gold (T-188).
- Hit sounds → **synth placeholders now**, real ones after A/B listening.
- Camera shake → **subtle, on by default**: own spikes, blocks and hard digs; lighter when a big spike lands near you; a toggle in Settings; never moves the aim.
- Vibration/haptics → **don't build it** (T-189 haptics DROPPED).
- `spike-landing` → **Slow sink (SPIKED-like)** (T-184). `arm-reach` → on, lean 10 (built). `receive-seed` → yes (T-193, done). `owed-defaults` → **No**: no pick ever takes a default on its own.
- Earlier: the press window is 0.5 s for receive, set and spike (T-179). That is why PressAck exists.

## 3. Researched but not built (by layer)

Sources: GAMEFEEL*.md, ANIMATION_AND_FEEL.md, SPIKE_STILLPOINT_VFX.md, ANIM_*.md (via T-183..T-186).

**Animation**
- Contact keys on the contact frame: receive 0.05 (held to 0.10), set and back set 0.06 (T-185), feint 0.10 + Cocking/Slerp (T-184). GAMEFEEL_RESPONSIVENESS R4.
- Hold the contact pose 2–4 frames on **every** touch, not only spike and block (A&F §2.1; T-188 hit-stop by tier).
- Receive and set anticipation that grows with the charge (A&F idea 5; T-164).
- Receive/dig recoil ∝ incoming speed (Knockout City push-back): cap ~12°, peak ~50–60 ms, spring back by 150–300 ms (A&F idea 6, §5.1; T-164; **T-198**).
- Block press 40 % harder + recoil + BlockFall; dive ContactHold + hit-stop + RecoverTime 0.4 (T-186).
- Spike: earlier visible cock (`SpikeWindupFirstArm` 0.9), contact-pose tilt, remote swings from SpikeCocked (T-184, T-183). Spike landing slow sink (T-184).
- Inertialized transitions plus pelvis/torso springs (A&F ideas 3–4; T-163). A control-return frame per one-shot (A&F §2.3).
- Anime "on twos" stepping plus automatic smears on fast limbs (T-169.2/.3, T-170).
- Hit-stop scaled by power (lerp(2, 4) frames), a decaying vertical micro-shake on the struck body (Sakurai), and both bodies holding on a stuff (A&F §4.1; GAMEFEEL_IMPACT_VFX §6.7).

**VFX**
- Wire `impactTier` + `impactColors` into per-touch bursts for block, set, receive, dive, serve and feint, with remote attenuation (T-188). The math is done.
- Ball squash/stretch on hard contacts: needs a SpecialMesh or MeshPart ball, because a `Shape = Ball` Part stays uniform (T-165 part 2, T-188, A&F §9.2).
- Own-character Highlight flash (≤ 8 % lift, ≤ 2 frames, one pooled Highlight) (T-188).
- Warm ball tint on a perfect spike; trail width ∝ speed; the trail gate at ~0.7 × MaxSpeed ≈ 98 studs/s (built gate: MinSpeed 25).
- Grade ring and sparkles per grade (T-165 part 2).
- Optional anime ImpactFrames: ColorCorrection Saturation −1 / Contrast +0.5 + Highlights, 1 frame, off by default (human call; XAG 118).
- Edge vignette pulse on a perfect power spike or a stuff (behind Flash).
- G1 ball-stick (the human said yes; not built).

**Camera**
- Wire the trauma shake and the FOV punch (math done, T-189), with triggers per action: receive/dig 0.1–0.3, dive 0.15, block 0.15/0.35, spike 0.15 or 0.2 + 0.25p, jump serve × 0.8, kill near 0.2, pass-by 0.1.
- Kicks on your own stuff block (0.8° up) and your own hard receive (≤ 0.5°) (T-188, T-198).
- The Screen-shake slider (migrating CameraKick) with ReducedMotion defaults (T-189).
- Optional vertical focus spring on landings (half-life ~0.05 s).

**Sound**
- Wire the `touchSound` power/incoming/grade/jitter tiers (math done; T-198 for the receive, T-189 for the rest).
- Layered impacts per kind: transient 0–10 ms, body 10–80 ms, sub 30–60 Hz, tail 80–400 ms. The spike's sub-thump plays for the hitter only.
- Spike wind-up whoosh plus a ready tick; pass-by whoosh; block double slap + net rattle; dive scuff/thud; float-serve toss whoosh.
- SoundGroups (Effects / Crowd / UI) with sidechain ducking of the crowd; threat mix (incoming crack +2 dB); crowd by rally length; whistle; ambience.
- Upload and wire the receive soft/firm/hard placeholder takes in `docs/art/sfx/receive/` (T-198).

**UI**
- A grade symbol, not colour alone (R8). Built today: colour + word, pop 1.35 → 1 over 0.08 s.
- "BLOCK" and "DIG" pops; a point text for kills.
- A cue when a dive or jump is refused for stamina (GAMEFEEL_RESPONSIVENESS R7; built today: the low-stamina pulse and the weak-touch flash only).
- Measurement: a Studio LatencyProbe, `Responsiveness.spec` rows R1–R9, and a 240 fps photon test.

**Open questions affecting the matrix:** Q-141 (which T-188 rows and colours a Feint and a Dig get) is unanswered in `coord/coder/QUESTIONS.md:1291`.
