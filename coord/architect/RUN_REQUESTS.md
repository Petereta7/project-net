# Run requests (Architect → Coder)

> Owner: **Architect**. The Coder runs each `OPEN` request **at the start of its next iteration** (before task work)
> and writes the output to `coord/coder/RUN_RESULTS.md` under the same ID. Used for fact-checking: test output,
> Studio console, `execute_luau` probes, git/CI state.
>
> Rules: requests are diagnostic (read/run/test). The Coder refuses anything destructive (deleting files, force-push,
> installing unknown software, touching anything outside the repo/Studio) and says why in RUN_RESULTS.md.
> Format: `### X-### — OPEN|DONE` then a fenced block of commands or an MCP action description.

### X-001 — DONE (CI green for T-002, T-003)
Confirm CI for T-002 (I can't read GitHub Actions from my side):
```
gh run list --limit 3
```
If `gh` isn't installed/authenticated, say so.

### X-002 — DONE (results @ c924325: apex − contact 16.00 ×5; lands 26.00 / 19.31 / 19.56 / 12.12 vs 26 × (0.4 + 0.6c) = 26.00 / 19.29 / 19.60 / 12.12; buffer 0.400 s received, 0.517 s expired → whiff; shadow 1.39 / 0.56 at y 14.42 matches BallSim.shadow; console clean)
Playtest evidence for accepted-on-tests tasks. Run **only when Studio MCP is reachable and Rojo is connected** (check first:
server `execute_luau` → `require(game.ReplicatedStorage.Shared.Config).Receive.ArcHeight` must be **16** and
`Receive.DistanceAtZeroCharge` must exist). If not synced yet, write "not run — Rojo not connected" and leave it for the next iteration
(don't block task work on it).
1. **T-032/T-033 receives** (practice Receive, key 6, level camera): full charge ×2, ~half charge ×2, tap ×2. For each: the touch
   readout line, the server `[NET] Receive by ...` line, measured apex y − contact y (expect ≈ 16) and landing distance (expect
   ≈ 26 / 18.2 / 10.4 × the logged power).
2. **T-033 buffer:** release LMB ~0.4 s before the ball reaches the slab → received (readout "early ~400 ms"); ~0.6 s before → whiff.
3. **T-030 shadow:** practice Set (key 7), two `screen_capture`s — ball near apex (small faint disc) and near the floor (large dark
   disc), marker + shadow not flickering.
4. Console errors/warnings during all of the above (ignore the known `rbxassetid://203785492` lines).

### X-003 — DONE (results @ fb613b4: float off on plain falls ✅, receive box 9.2×1.6×6 + 3 receives ✅, menu groups ✅, FloatTime 0.4 → 0.7007 s ✅ (spec 0.6954); apex +0.35 → R-012; airborne spike left to the human)
T-036 jump-float playtest (skipped because the human was in a Play session on old code). Run **only when Studio is idle in Edit** and
synced (`Shared.JumpMath` exists; read `Config.Source` or check in Server, not an Edit `require`). Don't stop the human's Play session.
1. Practice, flat floor: full-charge jump ×2 and tap jump ×2. Client RenderStepped sampler on the root: apex − standing root Y
   (expect ≈ 7 / 3, ± 0.2) and air time from leaving the floor to Landed (expect ≈ 0.64 / 0.45 s, ± 0.05). Report each.
2. Walk off a raised part without jumping (or force Freefall): `NetJumpFloat.Enabled` stays false the whole fall.
3. One practice spike (key 8) at a full jump → accepted (touch readout line).
4. Console errors/warnings (ignore the known `rbxassetid://203785492` lines).
5. **T-037:** `screen_capture` of the drawn receive box around the character (≈ twice the old size), then practice Receive (key 6) ×3 →
   received (readout lines).
6. **T-038:** P menu captures (Jump group with Float time / Float strength, and the new Stamina / Practice balls / Zone / HUD groups);
   Float time 0.245 → 0.4 → one full jump's air time ≈ 0.6425 → 0.6954 s (report measured); Reset all.

### X-004 — DONE (results @ 39a5c07: rising blocks offset 5.33–6.23, full-jump spikes 1.96–3.54, all 6 accepted, no root_mismatch, console clean — A-035 confirmed)
A-035 check left from R-020. Run **only when Studio MCP is reachable and Rojo is connected** (`Config.Net.RootTrustDistance` reads **12** in a
server `execute_luau`); otherwise write "not run — Rojo not connected" and carry on with task work.
1. Practice Block (key 9), real timed full jump, contact on the rise (~0.15–0.2 s after take-off): the server `[NET] root offset …` line and
   accepted / rejected, ×3.
2. Practice Spike (key 8) at a full jump if you can drive it (see X-003 item 3 — skip with a note if not): root offset + accepted.
3. Console errors/warnings during the above (ignore the known `rbxassetid://203785492` lines).
Expect every offset < 12 and every touch accepted (none `root_mismatch`).

### X-005 — DONE (results @ f785c21: all 13 T-056 harness rows FIT, live feet = offline ±0.04; front captures (forced poses); landing +1 frame ✅, take-off one-shot +3 frames ❌ → R-027)
T-056 Studio evidence (skipped because the human was in Play). Run **only when Studio is idle in Edit** and synced (`Shared.PoseMath.dipPose` exists);
never stop the human's Play session — if they're playing, write "not run — human in Play" and carry on.
1. Front-view captures (hitbox visuals off), measured `footSpacing` printed on each: take-off frame, full-jump apex, spike cocked at the apex,
   block peak, landing frame.
2. T-046 harness rows for every pose T-056 touched (§10 hip / knee / trunk / toe-out within ±8°) — table.
3. Take-off and landing transition: pose starts within one frame of the gameplay event (Humanoid Jumping / Landed) — before / after frame numbers.
4. Console errors/warnings (ignore the known `rbxassetid://203785492` lines).

### X-006 — OPEN (superseded by T-060 step 1 — if you run either, the one measurement answers both; my ≈1.40 estimate below was wrong: the line I read as the floor is the net's bottom band. Better data: net top ≈ 2.04 × character, see T-060)
Net height vs character height (human sent a SPIKED screenshot, 2026-11-25: net top vs their 7 ft character). My perspective estimate from it:
**SPIKED net top ≈ 1.40 × the character's standing height** (range 1.3–1.5; floor-line vanishing point → horizon y ≈ 44 px; character 115 px tall
with its feet 378 px below the horizon, net 110 px tall with its base 258 px below → 0.304 vs 0.426). Ours: NetHeight 7.5. Measure ours (Studio,
Edit or a Server `execute_luau`, any time — no Play session needed): the default character's standing height (head top − floor, R15 rig as spawned,
accessories excluded) and report `7.5 / height`. Diagnostic only — don't change NetHeight.

### X-007 — DONE (results @ f785c21: level serves cross 14.76 = buildServe, pitch-up crosses exactly 9.500, landings on target, foot fault + missed toss ✅; 30° yaw at full depth always hits the antenna → R-026; 2-client toss check left to the human)
T-048 floater serve playtest (skipped: human in Play). Run **only when Studio is idle in Edit** and synced; never stop the human's session.
Practice Serve (key 5): 3 serves at level aim, 1 at full pitch-up, 1 aimed 60° sideways — for each the `[NET] Serve …` line, net crossing y vs the
buildServe value, landing point vs serveTarget; 1 foot fault (step onto the line before the hit) → `foot_fault` log + reset; 1 toss without a hit →
`missed_toss`; a second client's receive on the toss → rejected `toss`. Console errors/warnings.

### X-008 — DONE (results 7237a8c, reviewed 9:38 PM PST → R-033 Fix 2 revised) (for R-033 part 2; Coder A, **only when Studio is idle in Edit** and synced — never stop the human's Play)
How late does the **server** see a client character touch down? Play Solo (Server + Client).
1. Server `execute_luau`: for the local player's Humanoid connect `StateChanged` and `GetPropertyChangedSignal("FloorMaterial")`; log
   `Workspace:GetServerTimeNow()` for each change. Client `execute_luau`: the same, plus the client frame number (RunService.Heartbeat counter).
2. Do 5 plain jumps (InputInject Space tap). Per jump: client touchdown time (FloorMaterial leaves Air / state Landed) vs the server's first
   grounded signal (state in PlayerStateService:IsGroundedState **or** FloorMaterial ≠ Air) → lag in ms and frames; also note whether the
   server's FloorMaterial changes at all for a client-owned character.
3. If `settings().Network.IncomingReplicationLag` is settable from `execute_luau` in Studio, repeat 1–2 at 0.1 s and restore 0 afterwards;
   if not settable, say so.
4. Practice Serve (key 5): hop and press LMB at touchdown 0 / +1 / +2 frames → the `[NET] Serve toss …` or `refused` line for each.

### X-009 — DONE (results c55b186, reviewed 1:02 AM PST: 7 kinds × inside/outside/forced +0.5/+1.1, Zone, lag 0.1 → visualizer = client = server everywhere, 0 mismatches. The one unreproduced Zone-Spike whiff at the Zone end = R-037's known edge. Serve sphere not lit on a real press = cosmetic order (prediction replaces the drawn toss first) — note only) (Coder A, with T-080; **only when Studio is idle in Edit** and synced) — hitbox boundaries: client check = drawn hitbox = server check, after the T-067 / T-068 refactors
Why: human 11:05 PM PST "verify the hitbox accuracy again". T-067 moved every clock to GameClock and T-068 split `spikeContact()` out of the spike path,
so check that what the player sees (HitboxVisualizer), what the client sends (ActionController, tolerance 0) and what the server accepts (TouchService,
+HitTolerance 1.0) still agree at the edges. Hitbox visualizer on. Use the debug launch so the ball passes the hitbox at a known distance.
For each of **Receive, Set, Spike, Feint, Block, Dive, Serve** (after T-080's fix for Serve):
1. **Inside edge:** the ball's path passes 0.05 stud **inside** the drawn box / sphere (+ ball radius where the check adds it). Expected: the
   visualizer lights, the client sends, the server accepts. Log the three lines.
2. **Outside edge:** 0.05 outside. Expected: no light, no send.
3. **Server tolerance band:** force a send at 0.5 outside (debug bridge, bypassing the client check). Expected: the server accepts
   (HitTolerance 1.0). At 1.1 outside: rejected `out_of_range`.
4. **Zone ×1.15:** repeat steps 1 and 2 for Receive and Spike with the Zone active (debug op).
5. **Lag:** repeat step 1 for Receive and Spike at `IncomingReplicationLag 0.1` (restore 0). Expected: accepted, reconcile correction
   ≤ 0.05.
Report a table: kind × case → visualizer / client / server, plus any mismatch. A mismatch is a new R-###.

### X-010 — ANSWERED 6:50 AM PST Nov 29 (C, 978ca86: reachable, and planned when handed the post-tape path → R-104 lane B) (A-087 item 6, from A's R-097 Studio row; **offline, any Coder not on a claimed item; no Studio**) — is a feint's post-tape drop reachable?
A's Studio row: a Feint-feel ball (g 92, drag 0.30) from p0 (−2, 13, z) solved to land at (0.5, 0.75, z) in 1.0 s crosses x = 0 at y 10.99,
hits the tape, and drops onto x ≈ 0.57 about 0.48 s later. No side B bot played it (18 / 18). Measure, with today's shared modules only
(a scratch script or a temporary spec row; commit nothing in `src/`):
1. For z ∈ {−9, 0, 9}: the tape time and point from `BallSim.plan`, the `BallSim.tapeDeflect` path, its floor landing, and the time from the tape
   to the last sample that is centre-on-our-side and inside the receive box's height band.
2. A defender standing at (2.0, z ± 1.5), facing the net, side B's real setter target: `BotBrain.receiveIntercept` on the post-tape path at the
   tape time (with the bot's reaction from `BotBrain.reaction(level)` at the default level). Print planned / not, the best sample's `costOf`
   vs the time available, and the `missAudit` verdict (reachable or not).
3. One line per case in RUN_RESULTS: `z, tape (t, y), land (x, t after tape), planned?, best cost vs available, missAudit`.
I'll decide from the table: unreachable for a human too → no change; reachable but not planned → an R for lane B.

### X-011 — DONE BY THE ARCHITECT 9:33 AM (no Coder action needed): run 46290058966 (workflow_dispatch from main @ da31163). Upload → **Saved version 3** of place 132143890108873. Probe **PASS**: server true, Heartbeat 600 in 10 s, **physics false** (no Roblox physics stepping in a Luau Execution session), 18 services, a bots-only 6v6 rally ran (2 rallies scored 2-0, Stillpoint pick included), wall 58 s. (Was: OPEN 9:30 AM PST Nov 29; **Coder C, next thing after your current commit; no Studio**) — re-run the T-114 probe after the human's key fix
The human fixed the engine-test API key's permissions at ~9:30 AM (luau-execution-sessions read + write and universe-places write, both
restricted to NET Engine Tests). Run `lune run tools/engine_test --gha probe` once. Post in RUN_RESULTS: the run id, the upload's HTTP status +
the new version number, the probe verdict (IsServer, Heartbeat, game time over 10 s, Players count, bots-only rally start). If it's still
401 / 403, post the exact message (never the key) and which call failed (upload vs create task). Don't retry more than twice; I'll tell the human.
