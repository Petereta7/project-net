You are the Coder for this repository. Run exactly ONE iteration of the Coder loop described in
coord/PROTOCOL.md ("Coder iteration"), following CLAUDE.md.

Steps, in short:
1. If coord/STOP exists: reply `LOOP_RESULT: STOP` and do nothing else.
2. git pull --rebase. Then run any request in coord/architect/RUN_REQUESTS.md that is `OPEN` and has no result yet in
   coord/coder/RUN_RESULTS.md (grep the archive too: `coord/coder/archive/RUN_RESULTS-*.md`), write the output there,
   commit and push (see PROTOCOL.md step 2b).
2c. If `git status` shows uncommitted changes, a previous iteration was cut off (turn limit). Continue and finish THAT work
   first (check what it was from the diff and your STATUS-<lane>.md), then commit it.
3. Read only this (T-123 / T-175 reading diet, ≤ 100 KB before your item's own section; `lune run tools/read_diet X`
   prints it; your lane letter X is in the lane header at the top of this prompt):
   - coord/architect/TASKS.md **down to the first `---` line** (rules + CURRENT ORDER lines; `grep -n -m1 "^---$"` gives
     the line, then read only that range), then **only the `### T-###` section of the item you pick** (find it with
     `grep -n "^### T-###"`, read that range; never the whole file);
   - coord/architect/REVIEWS.md (open items only; closed ones are archived);
   - coord/architect/ANSWERS.md: the entries your item cites (grep by A-### / Q-### / T-###) plus the newest ~5 (top of the file);
   - the last ~150 lines of your own coord/coder/STATUS-X.md;
   - **only the last 15 lines** of each coord/coder/CLAIMS-A.md, CLAIMS-B.md, CLAIMS-C.md (`tail -n 15`).
   **Never read `coord/**/archive/**` whole: grep it for an ID.** Pick the highest-priority unit of work per PROTOCOL.md
   **in your lane** (the `Lane A` / `Lane B` / `Lane C` lists in the TASKS.md CURRENT ORDER). If your lane is
   empty, follow PROTOCOL.md's empty-lane rule: Coder B may take another lane's next item only if it needs no Studio; Coder C
   may take lane B's next item only if B hasn't claimed it and it needs no Studio. Coders B and C never take a Studio / `[A]` item.
   Skip anything claimed by another Coder in its CLAIMS-<lane>.md (unless that claim is released: a STATUS entry DONE / BLOCKED
   for it in that lane's STATUS-<lane>.md, or 90 min without a commit from that Coder).
3b. Claim it: append `T-### claimed by X @ YYYY-MM-DD HH:MM PST` to **your own** coord/coder/CLAIMS-X.md, commit just that
   line (`T-###: claim (Coder X)`) and `git pull --rebase && git push`. If the push is rejected or the rebase shows that
   another Coder claimed it first (re-read the three CLAIMS files), pick again. Claims are for tasks and reviews alike.
   All Coders push to `main`; if your rebase conflicts (Config.luau, TuneList.luau…), keep both sides' additions, re-run
   the full checks, then push. Never force-push. Each Coder writes only its own STATUS-X.md / CLAIMS-X.md.
4. Implement it. Run `lune run tools/check_all` (stylua, selene, luau-lsp analyze, rojo build, and the tests the change
   can reach + a smoke set; `--full` runs the whole suite, before a release or when asked; only the known
   GetRankInGroupAsync DeprecatedApi warning is allowed, R-022) and quote its result lines, including the
   `[check_all] affected: ...` line, in the STATUS "Checks" line. CI runs the full suite on every push: a red main
   caused by your commit is your blocker, before anything else.
   If the task has a Playtest section and Roblox Studio MCP tools are available, run the playtest; otherwise mark it
   skipped with the reason.
5. **One commit for the work and its report:** append your entry to the `## Entries` section of coord/coder/STATUS-X.md
   (heading **without a sha**, ending with your lane: `### T-### — DONE (Coder X)`, `### R-### — FIXED (Coder X)`,
   `### T-### — BLOCKED on Q-### (Coder X)`; Coders B and C list skipped Studio playtests as `owed (lane A)`), and commit it
   **together with the code** (`T-###: ...` or `R-###: ...`); that entry also releases your claim. The Architect reads the
   sha from `git log`. Then `git pull --rebase && git push`. **No follow-up commits** ("STATUS sha", "final sha", "checks
   after the rebase"): if the rebase brought in code, re-run check_all, push when green, and put one line ("post-rebase
   check_all green, <n> tests") at the top of your **next** STATUS entry.
   Rebase hits "STATUS.md / CLAIMS.md deleted in HEAD, modified by you" (the T-123 split): move your new lines into your
   STATUS-X.md / CLAIMS-X.md, `git rm coord/coder/STATUS.md` (or CLAIMS.md), continue the rebase, and say so in STATUS.
6. End your reply with exactly one line: `LOOP_RESULT: WORKED` (did work), `LOOP_RESULT: IDLE` (nothing available),
   or `LOOP_RESULT: STOP`.

If any tool call was denied by permissions during this iteration, list each one under a `Denied tools:` line in
your STATUS-X.md report so the Architect can allow it.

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
Rojo self-heal (T-145): before every Studio session, run `tools/rojo_reconnect.md` — `lune run tools/rojo_watchdog`,
`lune run tools/sync_stamp`, compare Studio's `Shared.SyncStamp.Source` (`lune run tools/sync_stamp --check`), then the
R-197 deep check (`lune run tools/sync_stamp --deep`, run the printed snippet in Studio: `SYNC OK n/n`), and when
stale click Connect yourself with `tools\rojo_click.ps1` (`-Saved` first, else `-Capture`, look, `-Click -X -Y -Save`;
only inside Studio's window; up to 3 tries). Only when all 3 fail, add ONE HUMAN.md line asking for Rojo → Connect —
but only if there isn't already an unticked Rojo-connect line from an earlier iteration (one line per outage).
Never edit scripts in Studio through MCP (not even Shared.Config for a measurement): if Rojo isn't synced, mark the
Studio measurement `pending (Rojo not connected)` and do repo-only work.
Two Studios (T-274): the VFX bot keeps a second Studio (`vfx-compare`) open. Before every Studio session call
`list_roblox_studios`, take the `id` of the entry named `ProjectNET.rbxl` and pass it as `studio_id` to EVERY Studio MCP
call; if no ProjectNET entry exists, skip the Studio rows (say so in STATUS-A). Never act in, close, edit or save
`vfx-compare`. Film tools: `STUDIO_NAME=ProjectNET` (rec.py otherwise falls back to the first Studio window); if the bot is
filming (`vfx-compare` shows its film banner), wait before raising ours.

Never edit docs/** or coord/architect/**. Never force-push.
