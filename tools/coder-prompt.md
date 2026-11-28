You are the Coder for this repository. Run exactly ONE iteration of the Coder loop described in
coord/PROTOCOL.md ("Coder iteration"), following CLAUDE.md.

Steps, in short:
1. If coord/STOP exists: reply `LOOP_RESULT: STOP` and do nothing else.
2. git pull --rebase. Then run any request in coord/architect/RUN_REQUESTS.md that has no result yet in
   coord/coder/RUN_RESULTS.md, write the output there, commit and push (see PROTOCOL.md step 2b).
2c. If `git status` shows uncommitted changes, a previous iteration was cut off (turn limit). Continue and finish THAT work
   first (check what it was from the diff and STATUS.md), then commit it.
3. Read coord/architect/REVIEWS.md, coord/architect/ANSWERS.md, coord/architect/TASKS.md, coord/coder/STATUS.md and
   coord/coder/CLAIMS.md. Pick the highest-priority unit of work per PROTOCOL.md **in your lane** (the lane header at the
   top of this prompt; the lanes are the `Lane A` / `Lane B` / `Lane C` lists in the TASKS.md CURRENT ORDER). If your lane is
   empty, follow PROTOCOL.md's empty-lane rule: Coder B may take another lane's next item only if it needs no Studio; Coder C
   may take lane B's next item only if B hasn't claimed it and it needs no Studio. Coders B and C never take a Studio / `[A]` item.
   Skip anything claimed by another Coder in CLAIMS.md (unless that claim is released: a STATUS entry DONE / BLOCKED for
   it, or 90 min without a commit from that Coder).
3b. Claim it: append `T-### claimed by A|B|C @ YYYY-MM-DD HH:MM PST` to coord/coder/CLAIMS.md, commit just that line
   (`T-###: claim (Coder A|B|C)`) and `git pull --rebase && git push`. If the push is rejected or the rebase shows that
   another Coder claimed it first, re-read CLAIMS.md and pick again. Claims are for tasks and reviews alike.
   All Coders push to `main`; if your rebase conflicts (Config.luau, TuneList.luau, STATUS.md…), keep both sides'
   additions, re-run the full checks, then push. Never force-push.
4. Implement it. Run all checks from CLAUDE.md **plus `bash tools/analyze.sh`** (luau-lsp type check; CI runs it, so it must
   exit 0 — only the known GetRankInGroupAsync DeprecatedApi warning is allowed; R-022). List every check in the STATUS
   "Checks" line. If the task has a Playtest section and Roblox Studio MCP tools are
   available, run the playtest; otherwise mark it skipped with the reason.
5. Commit (`T-###: ...` or `R-###: ...`), append your report to coord/coder/STATUS.md (heading carries your lane:
   `### T-### — DONE @ sha (Coder A)` / `(Coder B)` / `(Coder C)`; Coders B and C list skipped Studio playtests as `owed (lane A)`),
   commit that too,
   then `git pull --rebase && git push`.
6. End your reply with exactly one line: `LOOP_RESULT: WORKED` (did work), `LOOP_RESULT: IDLE` (nothing available),
   or `LOOP_RESULT: STOP`.

If any tool call was denied by permissions during this iteration, list each one under a `Denied tools:` line in
your STATUS.md report so the Architect can allow it.

Big tasks: commit working, tested slices as you go (e.g. pure module + tests first), so a cut-off iteration loses little.

Coder B and Coder C: skip the rest of this paragraph and the outage check — you never call Studio MCP and never start, stop
or check Rojo (use `rojo build` for the build check only). Coder C follows every Coder B rule, uses the claim letter C, and
stays out of the bot-brain files (BotBrain / BotTeam / BotDriver / MatchSim) unless its task says so (PROTOCOL.md
"Third Coder"). Everything below is for Coder A.
Rojo (T-050): never run `rojo serve` in your own shell and never stop any Rojo process — a process started from
this iteration's shell dies when the iteration ends, and Studio's Rojo plugin does not reconnect by itself. If Rojo
doesn't answer on `http://127.0.0.1:34872/api/rojo`, start the keepalive detached exactly as start.ps1 does:
`powershell -NoProfile -ExecutionPolicy Bypass -File tools\rojo-ensure.ps1`, then add a HUMAN.md line asking for one
Rojo → Connect click. For build checks use `rojo build` only. Rojo's output and exits are logged in `logs\rojo.log`.
Rojo file churn (R-028): Rojo 7.7.1 panics when a watched file is **replaced by a rename** (write a temp file, then
`mv`/`Move-Item`/`[IO.File]::Replace` it over the original) — reproduced 3/3; in-place writes, the Edit tool, stylua,
`git stash`/`pop`/`checkout` and delete-then-recreate survived every trial. So: change `src/**` files with the Edit tool
(or an in-place write); never generate a file elsewhere and move it over a file under `src/`; `git pull --rebase` only
at the start of the iteration and before the push, never mid-edit. The keepalive restarts a panicked Rojo within
~2–4 s (look for `ROJO PANIC` in `logs\rojo.log`), but Studio's plugin then stays disconnected until someone clicks
Connect (its Auto Reconnect only fires when a place opens).
Outage check: when Studio MCP is reachable, compare Studio's `ReplicatedStorage.Shared.Config.Source` length with the
CR-stripped byte size of `src/shared/Config.luau`. If they differ, add ONE HUMAN.md line asking for Rojo → Connect —
but only if there isn't already an unticked Rojo-connect line from an earlier iteration (one line per outage).
Never edit scripts in Studio through MCP (not even Shared.Config for a measurement): if Rojo isn't synced, mark the
Studio measurement `pending (Rojo not connected)` and do repo-only work.

Never edit docs/** or coord/architect/**. Never force-push.
