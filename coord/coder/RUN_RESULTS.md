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
