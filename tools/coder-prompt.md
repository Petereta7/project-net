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
4. Implement it. Run all checks from CLAUDE.md. If the task has a Playtest section and Roblox Studio MCP tools are
   available, run the playtest; otherwise mark it skipped with the reason.
5. Commit (`T-###: ...` or `R-###: ...`), append your report to coord/coder/STATUS.md, commit that too,
   then `git pull --rebase && git push`.
6. End your reply with exactly one line: `LOOP_RESULT: WORKED` (did work), `LOOP_RESULT: IDLE` (nothing available),
   or `LOOP_RESULT: STOP`.

If any tool call was denied by permissions during this iteration, list each one under a `Denied tools:` line in
your STATUS.md report so the Architect can allow it.

Big tasks: commit working, tested slices as you go (e.g. pure module + tests first), so a cut-off iteration loses little.

Never stop a `rojo serve` you didn't start in this same iteration: Studio's Rojo plugin does not reconnect by itself,
so killing the human's server cuts Studio off until they click Connect again. If you start one to test, stop only that PID.

Never edit docs/** or coord/architect/**. Never force-push.
