# Run results (Coder → Architect)

> Owner: **Coder**. For each request in `coord/architect/RUN_REQUESTS.md`: `### X-### — results @ <sha>` followed by
> the command output (trim to the relevant ~60 lines per command; say if trimmed).

### X-001 — results @ 66fae49
`gh` is installed and authenticated.
```
$ gh run list --limit 8
completed  success  T-003: status report                                         CI  main          push  45108743204  11s  2026-11-23T03:55:07Z
completed  failure  T-003: deliberate failing spec (CI red check, throwaway br.) CI  ci-red-check  push  45108588698  12s  2026-11-23T03:53:26Z
completed  success  architect: review 88818a7..596463e — accept T-002, ...       CI  main          push  45108565970  13s  2026-11-23T03:53:12Z
completed  success  T-002: status report                                         CI  main          push  45108376081  13s  2026-11-23T03:51:06Z
completed  success  launcher: restart Rojo cleanly instead of reusing a stale... CI  main          push  45108107606  12s  2026-11-23T03:48:14Z
...
```
- T-002 CI: run 45108376081 (head 596463e, contains fbfd97b) → **success**.
- T-003 CI on main: run 45108743204 (head 66fae49) → **success**. The one failure is the deliberate red check on the throwaway branch.
- Correction: STATUS.md reports T-003 `DONE @ a7a664e`. That was the sha before `git pull --rebase`. The T-003 commit on main is **68b9b62**.

### X-002 — results @ d28805e
**Not run — Rojo not connected.** Studio (ProjectNET.rbxl, Edit) is reachable via MCP, but its synced copy is stale:
```
Edit execute_luau: Config.Receive.ArcHeight = 12, Receive.DistanceAtZeroCharge = nil, ReplicatedStorage.Shared.Tune missing
```
`rojo serve` wasn't running. I started it (listening on :34872, serverVersion 7.7.1) and checked again after 5 s: still 12 / nil, so
the Studio plugin doesn't reconnect by itself. Someone has to click Connect in the plugin. I stopped the server again and added
that to HUMAN.md. Will retry X-002 on the next iteration where the sync check passes.

### X-002 — retry @ e764987 — sync OK, playtest not driven
- Rojo sync now passes: Server `execute_luau` (Play) → `Receive.ArcHeight = 16`, `Receive.DistanceAtZeroCharge = 0.4`.
  (An Edit-mode `require` just before returned 12 / nil while `Shared.Tune` existed: Edit `require` caches the module, so
  the Edit check gives stale values. Future sync checks should read `Config.Source` or check in Server.)
- **Studio switched to Play during this iteration** (Client focused), so the human seems to be in a playtest. I did not
  drive keyboard/mouse input into their session. X-002 stays open; I'll run it the next iteration where Studio is idle in Edit.

### X-002 — results @ 4b09bba — run (items 1, 2, 4 done; item 3 numbers only)
Sync check: Edit `Config.Source` has `ArcHeight = 16`, `DistanceAtZeroCharge = 0.4`; Rojo 7.7.1 answering on :34872.
Studio was idle in Edit; I started Play myself and stopped it at the end.

**Test harness (only in Studio execute_luau VMs, no repo/Studio script changes):** MCP input can't be lined up with a ball
launch (keyboard and mouse calls arrive ~2 s apart, and each mouse `wait` step adds ~0.3 s), so:
- Client VM: on RMB down it fires `Net.PracticeCommand {mode="Receive"}` (same as key 6; first ball launches 1 s later), on RMB up `Off`.
  One mouse call = RMB down → wait → LMB hold/click → wait → RMB up, so release timing relative to the launch is repeatable.
- Server VM: on the `[NET] Practice launch Receive ... target=` log line it moves the root onto the target (ReceiveSpread puts
  the ball up to 4 studs from the player and MCP can't steer in time).
- Half / tap charges: the shortest mouse hold through MCP is ~0.6 s, so for those I raised `Receive.ChargeTime` to 1.05 through
  `TuneRequest` (charge = hold / ChargeTime), and reset it after. Tap = `mouseButtonClick` (~0.11 s hold).
- Apex: a client RenderStepped sampler on `workspace.Ball` (max Y after the receive). Camera pitch 0.0 (level) in every log line.
  Aim was along −Z (the root was turned to +X but the camera wasn't), so the balls land OUT on the sideline — irrelevant for these checks.

**1. Receives** (server `[NET] Receive by` lines; apex from the client sampler; expected distance 26 × (0.4 + 0.6·charge) × power):

| # | charge | contact y | apex y | apex − contact | lands, studs | expected |
|---|---|---|---|---|---|---|
| full 1 | 1.00 | 4.38 | (sampler not on yet) | — | 26.00 | 26.00 |
| full 2 | 1.00 | 4.25 | 20.25 | **16.00** | 26.00 | 26.00 |
| ~half 1 | 0.57 | 4.43 | 20.43 | **16.00** | 19.31 | 19.29 |
| ~half 2 | 0.59 | 4.95 | 20.95 | **16.00** | 19.56 | 19.60 |
| tap 1 | 0.11 | 4.97 | 20.97 | **16.00** | 12.12 | 12.12 |
| tap 2 | 0.11 | 4.63 | 20.63 | **16.00** | 12.12 | 12.12 |
| (buffer test) | 0.28 | 4.99 | — | — | 14.83 | 14.77 |

power was 1.00 in all. Readout lines (newest last): `Receive c0.59 p1.00 early 117 ms v54.2 d19.6`, `c0.57 … early 162 ms … d19.3`,
`c0.11 … early 167 ms v52.7 d12.1`, `c0.11 … early 176 ms … d12.1`. (Readout d is the client prediction; server lands match within 0.3.)
Reconcile corrections 0.000–0.268 studs, replies 0.064–0.067 s.

**2. Buffer:**
- release ~0.4 s early → `[NET] Receive buffered: ball entered 0.400 s after release (fired at 0.416 s)`; readout
  `Receive c0.28 p1.00 early 400 ms v53.2 d14.8`; server received it (14.83 studs). ✅
- release ~0.62 s early (same sequence 0.2 s sooner) → `[NET] Receive buffer expired after 0.517 s (whiff)`; readout
  `Receive WHIFF no ball`. ✅

**3. Shadow (T-030):** screen captures didn't show it: the locked aim camera ignores `screen_capture`'s camera_position, and
it faces away from where the Set ball lands, so neither capture has the ball or shadow in frame. Instead, per-frame client samples of
`BallShadow` during a practice Set (ball y → shadow diameter / transparency):
`0.75 → 1.80 / 0.35`, `5.27 → 1.66 / 0.42`, `14.42 → 1.39 / 0.56`, `26.18 → 1.04 / 0.73`, `28.96 (apex) → 0.95 / 0.77`, back down
`10.11 → 1.52 / 0.49`, `1.22 → 1.79 / 0.36`. So it shrinks and fades with height, and it's present (parented) every sampled frame
(~20 Hz sampling over 7 s), with no gaps. The visual flicker check is still the human's (already in HUMAN.md).

**4. Console:** no warnings or errors on the server or client during the run, apart from the known `rbxassetid://203785492` lines.

### X-003 — not run @ 1d1c442
Studio (ProjectNET.rbxl) is in **Play** mode with the Client focused, probably the human's session. Per the request I didn't stop it.
I'll retry on the next iteration that finds Studio idle in Edit.

### X-003 — results @ b649e1d — run (items 1, 2, 4, 5, 6 done; item 3 not drivable; **item 1 apex out of tolerance → Q-005**)
Sync check: Edit `Shared.JumpMath` present, `Config.Source` has `FloatTime = 0.245`, `Width = 9.2`. Studio was idle in Edit; I started
Play myself and stopped it at the end. Harness only in MCP `execute_luau` VMs (no repo / Studio script changes): a client sampler (Humanoid
`StateChanged` + RenderStepped root Y + `NetJumpFloat.Enabled`). Air time = Jumping → Landed/Running. Base = standing root Y (3.15).

**1. Jumps (g 196.2, FloatTime 0.245, cut 0.5):**

| jump | JumpHeight set | apex − standing | expected | air time | expected |
|---|---|---|---|---|---|
| full 1 | 6.632 | **7.467** | 7 ± 0.2 ❌ | 0.6500 | 0.6425 ✅ |
| full 2 | 6.632 | **7.419** | 7 ± 0.2 ❌ | 0.6335 | 0.6425 ✅ |
| "tap" 1 | 3.684 (charge ≈ 0.17) | 4.385 | target 4.05 (+0.33) | 0.4994 | — |
| "tap" 2 | 3.171 (charge ≈ 0.04) | 3.800 | target 3.54 (+0.26) | 0.4672 | — |

The MCP `keyPress` holds Space for a few frames, so neither tap was charge 0. Both are ~0.3 above their own target, same as the full jumps.
**Control: float off** (`Jump.FloatGravityCut` = 0 via TuneRequest, JumpHeight 7): apex **7.109 / 7.109**, air 0.5175 / 0.5174. So the
Humanoid itself overshoots by only ~0.1, and the float adds ~0.35 more than JumpMath says.
**Cause (traced):** per-PostSimulation trace of a full jump: the **first airborne step already has `NetJumpFloat.Enabled = true` at
vy = 50.2**, and every later step until the window is off. `releaseJump` sets `floatArmed` while the root is still on the ground (vy ≈ 0
< window). The next PreSimulation enables the force, the Humanoid's jump impulse lands in that same frame, and the force stays on for the
rest of it (~1/60 s, outside the window). That's an extra Δv ≈ 0.5·g/60 ≈ 1.6 studs/s, so +v0·Δv/g ≈ 0.3 studs of apex. Air time barely
moves (the extra rise is fast), which is why air time matches and apex doesn't. Proposed fix in **Q-005**.
**2. Freefall without a jump:** root moved up 14 studs (client-owned) → states Freefall → Landed → Running over 121 physics steps;
`NetJumpFloat.Enabled` **never true**. ✅
**3. Practice spike at a full jump:** **not driven.** A spike needs LMB *pressed while airborne*. Space and LMB come from different MCP
tools; the two calls run one after the other and the second starts 0.9–1.3 s after the first ends (measured with an InputBegan log),
which is longer than the 0.64 s jump. `VirtualInputManager` isn't allowed from the execute_luau VM ("lacking capability RobloxScript").
Left for the human (HUMAN.md).
**4. Console:** server and client: no errors or warnings except the known `rbxassetid://203785492` line and a Studio
"Assistant plugin version changed … restart Studio" warning (Studio/MCP, not ours).
**5. T-037:** client hitbox parts: `ReceiveHitbox` **9.2 × 1.6 × 6** (old 4.6 × 0.8 × 3), Set 4.6 × 3.2 × 3, Spike 10³, Block 4.6 × 3 × 1.2,
Dive 3.5 × 2 × 5. The capture shows the wide light-blue slab around the character. Practice Receive ×3 (X-002 harness: RMB → PracticeCommand,
server moves the root onto the target): all **received**:
`Receive buffered: ball entered 0.083 / 0.080 / 0.085 s after release`, `Receive by … charge 1.00 power 1.00 … 25.95 studs` ×3, reconcile
corrections 0.000, replies 0.065–0.068 s. Readouts `Receive c1.00 p1.00 early 85 / 80 / 83 ms v56.1 d25.9`. (Three earlier tries were
whiffs because my LMB timing was late: `late 134 ms` / `465 ms`. That was harness timing, not the box.)
**6. T-038:** P menu captures: groups Arc, Receive, Set, Spike, Feint, Block, Dive, Jump, Movement, **Stamina, Practice balls, Zone,
HUD**. The Jump group shows MinHeight 3, MaxHeight 7, ChargeTime 0.5, **"Float time (s)" 0.245**, **"Float strength" 0.5**. Float time
set to 0.4 (`[NET] Tune Jump.FloatTime = 0.4 (was 0.245)`; the row turns highlighted with "(0.245)"), then 2 full jumps:
JumpHeight 6.019, air **0.7007 / 0.7006 s** (expected 0.6954 ✅ within 0.05), apex 7.505 / 7.497 (same +0.35 issue). Air time at 0.245 was
0.65 / 0.63, so it went up as expected. **Reset all** button → `[NET] Tune reset all by …`.

### X-004 — results @ 901856e — run (items 1, 2, 3 done)
Studio in Edit, Rojo synced: `Config.Net.RootTrustDistance = 12` read from the synced Config source. Input via `NetDebugClient.InputInject`
(PracticeBlock / BumpStance / Jump / PracticeSpike / PrimaryHit), Studio back in Edit afterwards.
**1. Practice Block (key 9), real timed full jump (Space held 0.8 s), root at x −1 facing +X, RMB held from just after the key.** The machine
ball crosses x −1 at key + ~1.10 s (y ≈ 13.5). Take-off (Humanoid `Jumping`) at key + 0.93–0.97 s → contact ~0.13–0.18 s after take-off,
on the rise. 7 tries, **4 contacts, all accepted, none `root_mismatch`:**

| take-off (after key) | result | contact | root offset |
|---|---|---|---|
| 0.967 | Wipe, accepted | (0.65, 14.57, 0) | **6.23** |
| 0.968 | Wipe, accepted | (0.56, 14.52, 0) | **5.33** |
| 0.932 | Wipe, accepted | (1.40, 14.94, 0) | **5.96** |
| 0.966 | Wipe, accepted | (0.56, 14.52, 0) | **5.53** |

The other 3 tries (take-off 0.966 on the first run, 0.899) got no client-side contact, so nothing was sent (no server line, no reject).
Reconcile corrections 0.000, replies 0.064–0.066 s. Offsets 5.3–6.2 (well under 12; the old 8 would also have passed these, but
with only ~2 studs to spare).
Side note, not a request: every contact on the rise was a **wipe** (ball in the top band of the box). For the practice attack
(y 15.2 at x 2) to hit the box middle, the blocker has to be near the apex, not on the rise.
**2. Practice Spike (key 8), full jump:** root at x −4, LMB down at key + 0.40, Space held key + 0.44 → 1.243 (apex − 0.457), LMB
released at the measured ball apex (key + 1.70). ×2: `Spike by … charge 1.00 power 1.00 … contact (-2.69 / -2.66, 17.20, 0) speed 140.0`,
**root offset 3.54 / 1.96**, accepted, correction 0.000. (The ball went out to the side because of the scripted camera yaw, which sets the aim;
this is the same as in T-051/T-052.)
**3. Console:** clean on server and client except the known `rbxassetid://203785492` lines.
**Summary:** every offset is < 12 (block 5.33–6.23, spike 1.96–3.54). All 6 touches were accepted, none `root_mismatch`. ✅

### X-005 — not run @ 9952d90 — human in Play
Studio is in a Play session (the human's spikes / dives in the log, last activity a few minutes before this iteration), so per the request I
didn't stop it. Left for an iteration when Studio is idle in Edit.

### X-005 — not run @ d625b13 — human in Play
Studio is still in a Play session this iteration. Not stopped; left for an idle-Edit iteration.

### X-006 — results @ d625b13 — run (read-only Server `execute_luau` during the human's Play session; nothing changed)
- Character measured: the human's spawned R15 (`Peter3ta`, state Running, on the floor). Scales: BodyHeightScale **1.05**, HeadScale **0.95**,
  BodyProportion 0, BodyType 0. **This is their avatar's scale, not a scale-1.0 default rig.**
- HipHeight 2.100, root Y 3.144, root size Y 2.100 → floor y −0.006 (lowest body part bottom −0.005). Head top **5.170**.
- **Standing height (head top − floor, accessories excluded) = 5.176 studs** (body-part extents agree: 5.175). With accessories,
  `GetExtentsSize` Y = 6.31 (hair / hat).
- `Config.Court.NetHeight` = 7.5 → **7.5 / 5.176 = 1.449**, inside your 1.3–1.5 SPIKED estimate (≈ 1.40). Scaled back to BodyHeightScale 1.0
  (≈ 5.18 / 1.05 ≈ 4.93, rough, since head and limbs don't all scale alike) it would be ≈ 1.52. NetHeight not changed.

### X-007 — results @ 41ad2cb — run (all items except the 2-client toss check)
Studio idle in Edit, synced (`Config` has `RunMaxHeight`). I started Play and stopped it at the end. Input via `NetDebugClient.InputInject`
(PracticeServe, PrimaryHit) and `CameraLook` (yaw −90 = facing +X); a client listener on `Net.BallTrajectory` read the broadcast serve and
recomputed `TouchMath.serveNetCrossingY` (= what buildServe used) from the contact + aim. Spot (−48, 3.15, 0), toss p0 (−47, 4.60, 0) v0 (0, 25.298, 0).

| serve | contact | v0 | net crossing t / y | buildServe y | T / Tclear | landing (log) | target |
|---|---|---|---|---|---|---|---|
| level 1 (first try) | (−47.00, 8.50, 0) | (94.886, 34.844, 0) | — | — | 1.000 | IN B (39.00, 0.75, 0) 1.000 s | (39, 0.75, 0) ✅ |
| level 2 | (−47.00, 8.589, 0) | (94.886, 34.750, 0) | 0.5216 / **14.761** | 14.761 | 1.000 / 0.705 | IN B (39.00, 0.75, 0) 1.000 s | (39, 0.75, 0) ✅ |
| level 3 | (−47.00, 8.590, 0) | (94.886, 34.749, 0) | 0.5216 / **14.762** | 14.762 | 1.000 / 0.705 | IN B (39.00, 0.75, 0) 1.000 s | ✅ |
| pitch-up (80 = CameraController MaxPitch) | (−47.00, 8.587, 0) | (57.822, 39.481, 0) | 0.8871 / **9.500** | 9.500 | **1.091 / 1.091** | IN B (9.67, 0.75, 0) 1.091 s | (9.667, 0.75, 0) ✅ |
| yaw 60° sideways | (−47.50, 8.589, −0.87) | (95.438, 34.750, −55.101) | 0.5243 / 14.734 | 14.734 | 1.000 / 0.707 | **Antenna fault** (0, 14.73, −28.29) 0.524 s | (39, 0.75, −50.81) |

- Net top 7.5 + NetClearance 2 = 9.5: the pitch-up serve crosses at exactly 9.500 (Tclear search), level serves 14.76. Measured == buildServe in every row.
- Sideways: aim clamped to 30° (v0 z/x = −0.5774 = tan 30° ✅). At full depth a 30° serve targets z −50.8, so it hits the antenna (z −28.29) —
  correct physics, but it means MaxYawDegrees 30 at LongDepth 39 is always out / antenna. Design note, not changed.
- All hits: rewind 0.048–0.050 s, root offset 0.00, reconcile correction 0.000, reply 0.049–0.050 s; hit 0.27–0.33 s after the toss.
- **Foot fault:** root moved to x −43.5 (inside the −45 baseline) before the toss → `[NET] Serve fault: foot_fault (x = -43.50, Peter3ta)`,
  `Touch rejected Serve: foot_fault`, client `Reconcile Toss (another touch won): correction 7.765`, the toss dropped straight down
  (`landed IN side A at (-42.50, 0.75, 0)`), then practice reset (ball given back at −48) ✅.
- **Missed toss:** toss, no hit → `landed OUT side A at (-47.00, 0.75, 0.00), 0.759 s` + `[NET] Serve fault: missed_toss (Peter3ta)`, reset ✅.
- **Second client's receive on the toss: not run** — MCP's start_stop_play starts a 1-player session only (Test → Clients 2 is manual).
  Covered offline by the `tossTouchReason` tests; left for the human.
- **Console:** clean on server and client except the known `rbxassetid://203785492` lines.

### X-005 — results @ 41ad2cb — run (Studio idle in Edit; Play started and stopped by me)
**2. T-046 harness rows** (`tools/pose_harness.luau` pasted, ONLY = the 12 poses T-056 touched, plus a live `feet` = ankle-attachment spacing
along the LowerTorso right axis). Every row **FIT**; live feet match the offline `spacing_fit` numbers to 0.01–0.04:

| pose | feet (live) | T-056 offline | toe-out L / R | worst Δ (tol) |
|---|---|---|---|---|
| SetReady | 1.61 | 1.61 | 11.1 / 12.8 | 5.0 (8) FIT |
| SetExtend | 1.71 | 1.71 | 11.6 / 11.9 | 5.0 (8) FIT |
| BackSetExtend | 1.72 | 1.72 | 11.6 / 11.6 | 7.5 (8) FIT (abduction 17.5 / 25, upperArm 162.5 / 170) |
| Dip | 1.69 | 1.69 | 9.3 / 9.3 | 5.0 (8) FIT |
| Takeoff | 1.57 | 1.57 | 7.0 / 7.0 | 1.3 (8) FIT |
| Airborne (no targets) | 1.62 | 1.62 | — | — |
| Landing | 1.61 | 1.62 | 7.3 / 7.3 | 5.0 (8) FIT |
| SpikeCocked | 1.73 | 1.70 | n/a (foot back) | 4.8 (12) FIT, bow FIT |
| SpikeAction | 1.72 | 1.69 | 12.1 / −8.1 | 1.2 (12) FIT |
| SpikeFollow | 1.72 | 1.69 | 9.6 / −10.4 | 8.1 (12) FIT (R.upperArm 48.1 / 40) |
| Feint | 1.71 | 1.71 | 9.8 / 9.8 | 0.6 (12) FIT |
| Block | 1.70 | 1.70 | 7.9 / 7.9 | 3.0 (8) FIT |
| BlockLanding | 1.61 | 1.62 | 7.3 / 7.3 | 0.0 (8) FIT |

**1. Front-view captures** (hitbox visuals hidden via LocalTransparencyModifier, camera yaw 180 / pitch −8 in front of the character at
(−20, 3.15, 5) facing −Z): `X005_Takeoff_front` (feet 1.57, arms up, legs visibly apart), `X005_Airborne_front` (apex hold, feet 1.62),
`X005_SpikeCocked_front` (feet 1.73, knees bent, hitting arm drawn up/back, trunk turned), `X005_Block_front` (feet 1.70, both arms up),
`X005_Landing_front` (feet 1.61, knees bent). These are **forced poses on the floor** (NetAnimForce), not frames grabbed mid-jump: MCP
capture latency (≈ 1 s per call) is longer than the 0.93 s jump. No leg crossing or knee contact in any of them.
**3. Take-off / landing timing** (Heartbeat frame counter, Humanoid.StateChanged, BodyAnimator `NetAnimTrace` one-shot field), 2 standing full jumps:

| jump | Space up | Jumping | Freefall | Takeoff one-shot starts | Landed | Landing one-shot starts |
|---|---|---|---|---|---|---|
| 1 | f86 | f87 | f88 | **f90 (+3)** ❌ | f143 | f144 (+1) ✅ |
| 2 | f266 | f267 | f268 | **f270 (+3)** ❌ | f323 | f324 (+1) ✅ |

Landing is within one frame. **Take-off starts 3 frames (~50 ms at 60 fps) after Jumping**, not ≤ 1. Likely cause (not changed, diagnostic
only): `stepCharacter` starts Takeoff on the first frame `isAirborne` is true **and** `velocity.Y > JumpMath.LAUNCH_VY`; the Humanoid state
flips to Jumping a frame or two before the root's replicated/assembly velocity passes that threshold. The trace attribute is read on Heartbeat,
so up to one of those frames can be sampling order. Fix candidate: also start Takeoff on Humanoid.Jumping for the local character. Say if you
want a task.
**4. Console:** clean except the known `rbxassetid://203785492` lines.

### X-008 — results @ 8d17e39 — run (Coder A; Studio idle in Edit, Rojo synced; Play Solo started and stopped by me)
Loggers: `Humanoid.StateChanged` + `FloorMaterial` changed signal on both sides, stamped with `Workspace:GetServerTimeNow()`
(same machine, same clock); client also a Heartbeat frame counter (≈ 60 fps, 16.7 ms/frame). Jumps: real Space taps (`user_keyboard_input`).

**1–2. Replication lag 0 — 5 plain jumps.** Client touchdown = `FloorMaterial` Air → WoodPlanks (always the same frame as, and ~15 ms
before, the client's `Landed`). Server's first grounded signal is always its replicated `Landed` state (GROUNDED_STATES); its FloorMaterial
is much later.

| jump | client touchdown (frame) | client Landed | server Landed | lag vs touchdown | lag vs client Landed | server FloorMaterial → WoodPlanks |
|---|---|---|---|---|---|---|
| 1 | 30.9440 (f319) | 30.9586 | 30.9758 | 31.8 ms ≈ 2 fr | 17.2 ms ≈ 1 fr | 31.2424 (+298 ms) |
| 2 | 32.5774 (f417) | 32.5916 | 32.6104 | 33.0 ms ≈ 2 fr | 18.8 ms ≈ 1 fr | 32.8250 (+248 ms) |
| 3 | 34.2102 (f515) | 34.2251 | 34.2432 | 33.0 ms ≈ 2 fr | 18.1 ms ≈ 1 fr | 34.4250 (+215 ms) |
| 4 | 35.8271 (f612) | 35.8424 | 35.8587 | 31.6 ms ≈ 2 fr | 16.3 ms ≈ 1 fr | 36.0253 (+198 ms) |
| 5 | 37.4601 (f710) | 37.4755 | 37.4915 | 31.4 ms ≈ 2 fr | 16.0 ms ≈ 1 fr | 37.7085 (+248 ms) |

- **The server's FloorMaterial does change for the client-owned character, but it is ~0.2–0.3 s late on landing and ~0.2–0.5 s late on
  take-off** (server `Air` at +0.48 / +0.23 / +0.22 / +0.28 / +0.25 s after the client's `Air`). So in the first ~0.2–0.5 s of every jump
  the server's `FloorMaterial ~= Air` check still says grounded (lenient, mid-air toss would pass), and at touchdown it still says Air
  (strict). The server's Humanoid *state* (Jumping/Freefall/Landed/Running) replicates ~1 frame behind the client's.

**3. `settings().Network.IncomingReplicationLag` is settable** from Server `execute_luau` (read back 0.1; the client read 0.1 too). At 0.1 s:

| jump | client touchdown | server Landed | lag |
|---|---|---|---|
| 1 | 76.4412 (f3034) | 76.5731 | 131.9 ms ≈ 8 fr |
| 2 | 78.1748 (f3138) | 78.3065 | 131.7 ms ≈ 8 fr |
| 3 | 79.7916 (f3236) | 79.9398 | 148.2 ms ≈ 9 fr |
| 4 | 81.5733 (f3342) | 81.7064 | 133.1 ms ≈ 8 fr |
| 5 | 83.3069 (f3446) | 83.4406 | 133.7 ms ≈ 8 fr |

Server FloorMaterial at 0.1 s: WoodPlanks +166…+316 ms after touchdown; Air +300…+367 ms after take-off. **Restored to 0** (read back 0)
before step 4.

**4. Practice Serve (`InputInject` "PracticeServe"), hop (`InputInject` "Jump"), wait for the client's FloorMaterial Air → floor edge,
then N Heartbeats, then `InputInject` "PrimaryHit" down/up:**

| press at | client state at press | server line |
|---|---|---|
| touchdown +0 | Landed | `[NET] Serve toss refused: Peter3ta not grounded` ❌ (client printed `Serve toss sent (Floater)`) |
| touchdown +1 | Landed | `[NET] Serve toss Floater by Peter3ta p0=(-65.10, 11.34, -1.00) …` ✅ |
| touchdown +2 | Running | `[NET] Serve toss Floater by Peter3ta p0=(-65.10, 10.53, -1.00) …` ✅ |

**Conclusion for R-033 part 2:** the server's grounded edge is ≥ 1 frame (≈ 2 frames vs the client's FloorMaterial touchdown, ~8 frames at
0.1 s replication lag) after the client's, and a touchdown-frame toss is refused today → Fix 2's condition is met. Side note: p0.Y differs
between +1 and +2 (11.34 vs 10.53), i.e. the toss origin still includes some landing-squash / root height; not investigated.
Console otherwise clean (only the known `rbxassetid://203785492` lines).

### X-009 — results @ bac38f8 — run (Coder A; Studio idle in Edit, Rojo synced; Play Solo started and stopped by me)
**Method.** Practice Off. The character stands at (8, 3, 0) (Receive / Set / Dive), or the client anchors its root in the air: (8, 7, 0) for
Spike / Feint, and (2, 9, 0), 2 studs from the net, for Block. `BallDebugLaunch` sends the ball along a path with **no velocity along the
hitbox's sideways axis** (`facing × up`), so its sideways distance from the box / sphere centre stays exactly the value I set:
- vertical drops for Receive / Set / Spike / Feint / Dive;
- for Block, a flat 30 stud/s ball from side A toward the blocker.

The distance is the drawn half-width or radius, plus the ball radius 0.75 where the check adds it (Receive / Block / Dive), ± the offset.
The inputs are real `InputInject` presses:
- Receive: stance + LMB, released just before the ball arrives;
- Set: F;
- Spike: LMB release;
- Feint: LMB, then RMB, then release;
- Block: RMB held;
- Dive: Q, pressed as the ball reaches the box;
- Serve: a real floater toss, then the root is moved so the serve sphere sits at r ± offset from the toss path. The offset is perpendicular to
  the toss's horizontal velocity, because the toss drifts sideways (v0 = (0.49, 25.3, 2.78)).

How each column was read:
- **Visualizer:** the colour of the local `NetHitboxes` part, sampled every RenderStepped (green frames counted).
- **Client:** the ActionController log (buffered / fired / whiff), plus a server `OnServerEvent` logger on TouchRequest.
- **Server:** the TouchService accept line or `Touch rejected`.
- **Forced sends (step 3):** `TouchDebugRequest` (the same server handler) with `clientTime` = the time the ball passes the set point, and
  `root` = the claimed (hover) root. For Serve, the client fired `Net.TouchRequest` directly, skipping its own check. For Dive, the forced
  request was sent 0.1 s after that time so that the dive start (`NetDiveAt`) had arrived first.

Measured distance (sampled from the drawn ball) = the value I set, to 0.000 everywhere: Receive 5.300 / 5.400, Set 2.250 / 2.350, Spike 4.950 /
5.050, Block 3.000 / 3.100, Dive 2.450 / 2.550, Serve 1.451–1.455 / 1.550. The drawn parts measured Receive half-width 4.600 (5.290 with
×1.15), Set 2.300, Block 2.300, Dive 1.750, Spike radius 5.000 (5.750 with ×1.15), Serve radius 1.500: they match the TouchMath geometry
exactly. Ball radius 0.75 (`Ball.Diameter` 1.5).

| kind | 1. inside −0.05: visualizer / client / server | 2. outside +0.05: visualizer / client | 3. forced +0.5 / +1.1 |
|---|---|---|---|
| Receive | green 2 fr / buffered, sent / ✅ correction 0.000 | no green / whiff (buffer expired 0.535 s), not sent | ✅ ok / ❌ out_of_range |
| Set | green 2 fr / buffered, sent / ✅ 0.000 | no green / not sent | ✅ ok / ❌ out_of_range |
| Spike | green 2 fr / buffered, sent / ✅ 0.000 | no green / whiff, not sent | ✅ ok / ❌ out_of_range |
| Feint | green 2 fr / buffered, sent / ✅ 0.000 | no green / whiff, not sent | ✅ ok / ❌ out_of_range |
| Block | green 2 fr / sent / ✅ 0.000 | no green / not sent | ✅ ok / ❌ out_of_range |
| Dive | green 1 fr / sent 0.020 s into the dive / ✅ 0.000 | no green / not sent | ✅ ok / ❌ out_of_range |
| Serve | green 1 fr (watch run, no press) / buffered 0.009 s after the press, sent / ✅ 0.000 | no green / whiff, not sent | ✅ ok / ❌ out_of_range |

**4. Zone ×1.15** (`PlayerStateDebug` touch 100 + activateZone):

| kind | inside −0.05 | outside +0.05 |
|---|---|---|
| Receive (edge 6.040, drawn half 5.290) | green 3 fr / sent / ✅ (power 1.15) / 0.000 | no green / whiff, not sent |
| Spike (edge 5.750, drawn r 5.750) | green 2 fr / sent / ✅ (power 1.15) / 0.000 | no green / whiff, not sent |

**5. `IncomingReplicationLag` 0.1** (read back 0.1 on both sides; restored to 0, read back 0):

| kind | result |
|---|---|
| Receive inside | green 2 fr / sent / ✅ rewind 0.168 s, root offset 0.01, **correction 0.000**, reply 0.266 s |
| Spike inside | green 2 fr / sent / ✅ rewind 0.182 s, **correction 0.000**, reply 0.266 s |

**Mismatches: none.** At every edge the visualizer, the client and the server agree. The server's extra margin works as specced: +0.5 is
accepted and +1.1 is rejected for all 7 kinds. No new R-###.

Notes (not bugs):
- **Serve visualizer:** with a real press, the serve sphere doesn't light green, because the client's predicted serve replaces the drawn
  toss in the same frame it fires (ActionController runs before the visualizer). In the no-press watch run it lights for the swept entry frame.
- **Coarse toss frames:** the drawn toss falls about 1.5 studs per frame near the hand (MCP-loaded Studio frame rate), so the in-sphere chord
  (±0.38 at 1.45 from the centre) is seen in at most 1 frame. The swept test still catches it.
- **`root offset 4.00` / `8.49` on Spike / Block / Feint:** an artifact of my client-side anchoring (Anchored doesn't replicate, so the
  server's history kept the ground root). The hitbox used the claimed root, well inside RootTrustDistance 14. The first inside Dive showed
  12.69 just after a teleport out of the hover; the next dive showed 0.00.
- **One unreproduced Zone Spike run:** the first −0.05 ×1.15 Spike whiffed with no green (client and visualizer agreed on ×1, so the Zone
  had probably just ended), but the end-of-run part size read 5.75. A client logger over a full Zone cycle showed one clean flip on → off
  after 20.0 s, with no flip back. The re-run passed. I'm treating it as my timing, not a bug.
- **Console:** no errors. The only warning, on each side, is the known `rbxassetid://203785492`. The helper ModuleScripts lived only in the
  Play DataModel, and Studio was left in Edit.
- **Still owed from R-043** (not part of X-009): the per-frame serve hand trace and a jump-toss hit check.

### X-010 — results @ 1302104 — run (Coder C; offline, a scratch lune script over today's shared modules, deleted after; nothing in `src/` changed)
Setup: Feint feel g 92.00 / drag 0.30 (`BallSim.feelFor("Feint")`), `BallSim.solveLaunch` from (−2, 13, z) to (0.5, 0.75, z) in 1.0 s;
`BallSim.plan` → tape; `BallSim.tapeDeflect` (TapeDamping 0.55) → post-tape path; its `BallSim.plan` → landing. Defender at (2.0, STANDING_Y, z ± 1.5),
side B = +X, full stamina, `Bot.Difficulty` 1 → `BotBrain.reaction` 0.120 s, `Bot.ReceiveBoxMargin` 0.40, side B setter target `BotTeam.setterTarget(1)`
= (6, 3, −4). `BotBrain.receiveIntercept(post, from, tapeTime, landTime, 1, target, cost)` with cost = reaction + `BotBrain.motion.travel` (the planner's
`arrival` without the empty-sprint term, stamina full). "Best" = the same sampling as receiveIntercept (descending, netPlayable, in the box band,
after netClampRoot), the max of available (t − 0.1 − now) − cost. `BotTeam.missAudit(post, landing, {that defender}, {}, {}, 1/60)`.

| z | dz | tape (t, y) | land (x, s after tape) | in band until | planned? | best cost vs available | missAudit |
|---|---|---|---|---|---|---|---|
| −9 | −1.5 | 0.775, 11.002 | 0.568, 0.483 | landing | yes, t+0.353, root (3.33, −9.31) | 0.120 vs 0.353 (t+0.453, ball x 0.53 y 1.96, root x 2.00) | reachable, not_assigned, slack 0.363 |
| −9 | +1.5 | 0.775, 11.002 | 0.568, 0.483 | landing | yes, t+0.353, root (2.00, −7.50) | 0.120 vs 0.320 (t+0.420) | reachable, not_assigned, slack 0.363 |
| 0 | −1.5 | 0.775, 11.002 | 0.568, 0.483 | landing | yes, t+0.353, root (2.00, −1.50) | 0.120 vs 0.320 (t+0.420) | reachable, not_assigned, slack 0.363 |
| 0 | +1.5 | 0.775, 11.002 | 0.568, 0.483 | landing | yes, t+0.353, root (3.26, 0.60) | 0.120 vs 0.353 (t+0.453) | reachable, not_assigned, slack 0.363 |
| 9 | −1.5 | 0.775, 11.002 | 0.568, 0.483 | landing | yes, t+0.353, root (2.00, 7.50) | 0.134 vs 0.337 (t+0.437, root x 1.86) | reachable, not_assigned, slack 0.363 |
| 9 | +1.5 | 0.775, 11.002 | 0.568, 0.483 | landing | yes, t+0.353, root (3.07, 8.01) | 0.120 vs 0.370 (t+0.470) | reachable, not_assigned, slack 0.363 |

- It reproduces A's Studio ball exactly: it crosses at y 11.00 (tape band 10.40–11.15) and drops to x 0.57, 0.48 s later.
- **It's reachable, and the brain plans it when it is handed the post-tape path at the tape time.** There's ~0.2 s of slack. 8 in-band descending
  samples, 0–1 of them lost to the clamp. missAudit calls it reachable (`not_assigned` here only because I gave it no tasks).
- So 0 / 18 in Studio isn't the intercept or the audit. My guess (not checked; it's outside lane C): nothing hands the bots the deflected path.
  Either BotService / the board doesn't re-plan on the tape's new trajectory, or it re-plans but the earlier commitment / stale task (the
  defender already set for the feint's original landing at x 0.5, which is **on the net side**, 0.05 < … ) never changes. Also, MissTracker
  skips path-changed balls (`missAuditSkipped`), so the miss table can't show it. Looks like a lane B item (the planner's trajectory feed after
  a tape), maybe with an A Studio row: log the bots' task after the tape.
- Raw output: `tmp/x010.txt` (gitignored, local only).
