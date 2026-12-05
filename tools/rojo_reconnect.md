# Rojo reconnect routine (T-145) — Coder A, before every Studio session

Studio's Rojo plugin drops after a PC sleep, a `rojo serve` restart or a WebSocket 400, and its Auto Reconnect (on, in the
plugin's Settings) only fires when a place opens. This routine brings it back without the human. Proven once on
2026-12-01 (captures `coord/coder/captures/t145-*`).

1. **Server:** `lune run tools/rojo_watchdog` → `ok` (a Rojo listens on 34872; never stopped or restarted), else it starts
   the keepalive detached through `tools/rojo-ensure.ps1` and waits ≤ 10 s.
2. **Stamp:** `lune run tools/sync_stamp` → writes `src/shared/SyncStamp.luau` (git-ignored) and prints the stamp.
3. **Check:** Studio MCP `execute_luau` (Edit), after `task.wait(3)`:
   `local m = game.ReplicatedStorage.Shared:FindFirstChild("SyncStamp") return m and m.Source or ""`
   then `lune run tools/sync_stamp --check "<that source>"` → `synced` = done. (Source, not `require`: Studio caches modules.)
3b. **Deep check (R-197, every session):** `lune run tools/sync_stamp --deep` (writes a new stamp, then the manifest
   `tmp/sync_manifest.json` and the snippet `tmp/sync_deep_check.luau`; prints the snippet). After `task.wait(3)`, run the
   snippet's text through MCP `execute_luau` (Edit) → `SYNC OK n/n` = done. `SYNC FAIL` lists each `stale` / `missing` /
   `extra` script by instance path: treat as stale (step 4), then re-run the snippet (no new `--deep` needed). A matching
   stamp alone is not enough (Dec 5: Rojo missed `FxMath` while the stamp was current).
4. **Stale / missing → click, from the PC shell** (`tools/rojo_click.ps1`; clicks only inside Studio's window, restores the cursor):
   1. `powershell -NoProfile -ExecutionPolicy Bypass -File tools\rojo_click.ps1 -Saved` (the remembered Connect point in
      `.cache/rojo-button.json`; refused if Studio's window size changed) → repeat step 3.
   2. Still not synced: `... -Capture` → read `.cache/rojo-studio.png`. In the Rojo widget:
      - an error box (e.g. "WebSocket error: 400") → click its **Okay**, capture again;
      - **Connect** (under `localhost 34872`) → `... -Click -X <x> -Y <y> -Save`;
      - **Disconnect** showing but stale → click Disconnect, capture, click Connect;
      - no widget → Plugins tab → Rojo toolbar button opens it, then capture again.
      Then repeat step 3. Up to 3 tries in all.
5. **All 3 fail:** one STATUS-A line with what the last capture showed, and one HUMAN.md "Rojo → Connect" line (only if no
   unticked one is already there). Park the Studio rows and do offline work.

Never: publish, edit scripts in Studio, change Studio or plugin settings, or click outside Studio's window.
Typical saved point (window 1936×1048, Rojo widget docked bottom right): Connect at (1857, 789).
