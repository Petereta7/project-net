You are the Coder for this repository. Run exactly ONE iteration of the Coder loop described in
coord/PROTOCOL.md ("Coder iteration"), following CLAUDE.md.

Steps, in short:
1. If coord/STOP exists: reply `LOOP_RESULT: STOP` and do nothing else.
2. git pull --rebase. Then run any request in coord/architect/RUN_REQUESTS.md that has no result yet in
   coord/coder/RUN_RESULTS.md, write the output there, commit and push (see PROTOCOL.md step 2b).
2c. If `git status` shows uncommitted changes, a previous iteration was cut off (turn limit). Continue and finish THAT work
   first (check what it was from the diff and STATUS.md), then commit it.
3. Read coord/architect/REVIEWS.md, coord/architect/ANSWERS.md, coord/architect/TASKS.md and coord/coder/STATUS.md.
   Pick the highest-priority unit of work per PROTOCOL.md.
4. Implement it. Run all checks from CLAUDE.md **plus `bash tools/analyze.sh`** (luau-lsp type check; CI runs it, so it must
   exit 0 — only the known GetRankInGroupAsync DeprecatedApi warning is allowed; R-022). List every check in the STATUS
   "Checks" line. If the task has a Playtest section and Roblox Studio MCP tools are
   available, run the playtest; otherwise mark it skipped with the reason.
5. Commit (`T-###: ...` or `R-###: ...`), append your report to coord/coder/STATUS.md, commit that too,
   then `git pull --rebase && git push`.
6. End your reply with exactly one line: `LOOP_RESULT: WORKED` (did work), `LOOP_RESULT: IDLE` (nothing available),
   or `LOOP_RESULT: STOP`.

If any tool call was denied by permissions during this iteration, list each one under a `Denied tools:` line in
your STATUS.md report so the Architect can allow it.

Big tasks: commit working, tested slices as you go (e.g. pure module + tests first), so a cut-off iteration loses little.

Rojo (T-050): never run `rojo serve` in your own shell and never stop any Rojo process — a process started from
this iteration's shell dies when the iteration ends, and Studio's Rojo plugin does not reconnect by itself. If Rojo
doesn't answer on `http://127.0.0.1:34872/api/rojo`, start the keepalive detached exactly as start.ps1 does:
`powershell -NoProfile -ExecutionPolicy Bypass -File tools\rojo-ensure.ps1`, then add a HUMAN.md line asking for one
Rojo → Connect click. For build checks use `rojo build` only. Rojo's output and exits are logged in `logs\rojo.log`.
Never edit scripts in Studio through MCP (not even Shared.Config for a measurement): if Rojo isn't synced, mark the
Studio measurement `pending (Rojo not connected)` and do repo-only work.

Never edit docs/** or coord/architect/**. Never force-push.
