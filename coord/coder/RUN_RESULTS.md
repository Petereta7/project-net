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
