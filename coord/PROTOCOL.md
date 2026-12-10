# Two-agent protocol (Architect ⇄ Coder)

This repo is the **only** channel between the two agents. Both are stateless between runs: everything that
matters must be written here and pushed.

| Role | Who | Runs | Owns (only it writes) |
|---|---|---|---|
| **Architect** | Claude (chat / claude.ai scheduled task) | about hourly | `docs/**`, `coord/architect/**` |
| **Coder** | Claude Code on the human's PC (loop script) | continuously | `src/**`, `tests/**`, tool configs, `coord/coder/**` |
| **Human** | You | whenever | `coord/HUMAN.md` (both agents may also append there), `coord/STOP` |

**File ownership is the rule that prevents merge conflicts.** Never edit a file the other role owns.
If you think one is wrong, say so in your own outbox.

## Files

| File | Writer | Purpose |
|---|---|---|
| `coord/architect/TASKS.md` | Architect | Task queue with specs + acceptance criteria |
| `coord/architect/REVIEWS.md` | Architect | Code review findings / fix requests |
| `coord/architect/ANSWERS.md` | Architect | Answers to coder questions |
| `coord/architect/STATE.md` | Architect | Last reviewed commit, current milestone, notes to future self |
| `coord/coder/STATUS-<lane>.md` (`A`, `B`, `C`) | That lane's Coder | Task completion reports, review-fix reports, check results (one file per lane, T-123; the old `STATUS.md` until T-123 part 1 lands) |
| `coord/coder/QUESTIONS.md` | Coder | Questions / proposals / blockers for the Architect |
| `coord/coder/CLAIMS-<lane>.md` | That lane's Coder | Claim lines (one file per lane, T-123; read all three before picking) |
| `coord/architect/archive/**`, `coord/coder/archive/**` | Owner of the parent folder | Finished history, moved verbatim. **Grep it for an ID; never read it whole** (T-123) |
| `coord/architect/RUN_REQUESTS.md` | Architect | Diagnostic commands for the Coder to run (`X-###`) |
| `coord/coder/RUN_RESULTS.md` | Coder | Output of those commands |
| `coord/HUMAN.md` | anyone (append only) | Things only the human can do; human feel-test notes |
| `coord/STOP` | Human | If this file exists, both loops exit immediately |
| `coord/hosts/<lane>` (`A`, `B`, `C`) | Human (written for him by the launcher, or by the Architect when he asks in chat) | Which computer runs that lane (its `COMPUTERNAME`). A loop on any other computer saves its WIP to `wip/<lane>-<computer>` and exits (T-121) |

## IDs and formats

- Tasks `T-###`, reviews `R-###`, questions `Q-###`. IDs are never reused.
- **Task status** (Architect-owned, in TASKS.md): `OPEN` → `ACCEPTED` (or `CANCELLED`).
- **Coder report** (in STATUS.md): `### T-### — DONE @ <short sha>` with check results. Coder never edits TASKS.md.
- **Review status** (REVIEWS.md): `OPEN` → `CLOSED`. Coder reports `R-### FIXED @ <sha>` in STATUS.md; Architect verifies and closes.
- Severities: `blocker` (breaks build/game, security hole), `major` (wrong behaviour vs GDD, bad architecture), `minor` (style, naming, small cleanup).

## Coder iteration (one task per iteration, then exit — keeps context small)

1. If `coord/STOP` exists → output `LOOP_RESULT: STOP` and exit.
2. `git pull --rebase`.
2b. Run every request in `coord/architect/RUN_REQUESTS.md` that has no result yet in RUN_RESULTS.md; write outputs
    there, commit `X-###: results`, push. (Refuse destructive requests and explain.)
3. Pick work in this priority order:
   1. OPEN reviews with severity `blocker`, then `major` (not already reported FIXED in STATUS.md)
   2. Answers in ANSWERS.md that unblock a task you're waiting on
   3. First `OPEN` task in TASKS.md (top to bottom) that is not already reported DONE and whose
      dependencies are reported DONE (no need to wait for ACCEPTED)
   4. OPEN `minor` reviews
4. Do the work. Run the checks (`stylua --check src tests`, `selene src`, `lune run tests/run`, `rojo build`).
   If Studio is connected via MCP and the task has a Playtest section, run it.
5. Commit with message `T-###: summary` or `R-###: summary`, with the report appended to your lane's STATUS file **in the same commit**
   (heading without a sha; the Architect reads it from `git log`). **No bookkeeping-only commits** ("STATUS sha", "final sha", "checks after
   the rebase"): if a rebase before the push brings in code, re-run the checks, push when green, and note it in your next entry (T-123).
6. `git pull --rebase && git push` (retry up to 3 times).
7. Output `LOOP_RESULT: WORKED`. If there was nothing to do: append nothing, output `LOOP_RESULT: IDLE`.
8. Stuck after 2 real attempts? Write a `Q-###` in QUESTIONS.md, mark yourself blocked on that task in STATUS.md,
   move on to other work.

## Architect iteration (about hourly)

1. If `coord/STOP` exists → stop.
2. Pull. Read `STATE.md` for the last reviewed commit.
3. Review every commit since then (`git log <last>..HEAD`, `git diff <last>..HEAD`) against GDD.md,
   ARCHITECTURE.md coding standards, the task's acceptance criteria, and current Roblox API docs.
4. Write findings to REVIEWS.md. Mark tasks `ACCEPTED` when all acceptance criteria are met and no blocker/major reviews are open.
   Verify `R-### FIXED` reports and close them.
5. Answer new questions in ANSWERS.md.
6. Keep **3–6 OPEN tasks** queued: break down the next ROADMAP milestone into tasks as needed.
7. Read HUMAN.md feel notes → turn them into tuning tasks.
8. Update STATE.md (last reviewed sha, milestone, notes). Commit `architect: review <sha range>` and push.
9. When the final milestone (M8) is accepted and the human has signed off in HUMAN.md, write `ALL_DONE` in STATE.md.

## Describe-it-back (human, 10:45 PM PST Nov 28)
- Before the Architect turns a new mechanic description from the human into a spec, it restates it to the human as 3–5 concrete rules
  plus **explicit non-goals** (e.g. "no fixed angle bins", "situational, not always on"), and writes the task only after the human
  confirms. Small clarifications of an already-confirmed rule don't need a new round.
- Coders: a spec that seems to add structure the human's quoted words don't mention (categories, snapping, locked roles) → ask in
  QUESTIONS before building it.

## Rules for both
- Pull before you read, pull before you push. Never force-push. Never rewrite history.
- Small commits. Each one should build.
- No secrets in the repo (no API keys, no cookies, no .ROBLOSECURITY).
- If the two roles disagree twice on the same point, write it to HUMAN.md and let the human decide.


## Two Coders (human, 2026-11-25 ~8:10 PM PST)
Two Coder loops run at the same time on the human's PC, each in its **own clone**:
- **Coder A** (`C:\Users\Ahmet\Documents\project-net`, started by `Start ProjectNET.bat`): the only one that uses **Studio MCP** and **Rojo**.
  Takes **lane A** tasks (animation fits with captures, anything needing a playtest) and every owed Studio check / `X-###` request.
- **Coder B** (`C:\Users\Ahmet\Documents\project-net-b`, started by `Start ProjectNET B.bat`): **never** touches Studio MCP, never runs or
  restarts Rojo. Takes **lane B** tasks (pure logic, server / client code with offline tests, tools). Its Studio playtests are left as
  "owed (lane A)" in STATUS; Coder A runs them when Studio is free.
- **Lanes:** the Architect tags each queued item in the TASKS.md CURRENT ORDER line with `[A]` or `[B]`. A Coder only takes its own lane;
  if its lane is empty it may take the other lane's **next** item only if it is `[B]`-compatible (no Studio) — never an `[A]` item.
- **Claiming (prevents both doing the same task):** before starting, a Coder appends `T-### claimed by A|B @ <time>` to
  `coord/coder/CLAIMS.md`, commits and pushes **just that line**. If the push is rejected, `git pull --rebase`, re-read CLAIMS.md and pick
  again. A claim is released by the task's STATUS entry (DONE / BLOCKED) or after 90 min without a commit from that Coder.
- **Both push to `main`** with `git pull --rebase` right before every push. Rebase conflicts (most likely in `src/shared/Config.luau`,
  `TuneList.luau`, `coord/coder/STATUS.md`) are resolved by the Coder whose push failed — keep both sides' additions, re-run the full checks,
  then push. Never force-push.
- STATUS.md entries start with the lane: `### T-### — DONE @ sha (Coder B)`.

## Third Coder (human, 2026-11-28 1:20 PM PST: "sure lets try it out")
- **Coder C** (`C:\Users\Ahmet\Documents\project-net-c`, started by `Start ProjectNET C.bat`, built in T-105): the **same rules as Coder B**. It never
  touches Studio MCP and never runs or restarts Rojo. Its Studio rows are left as "owed (lane A)".
- **Lane C** = work that stays **out of the bot-brain files**, so B and C don't edit the same code: networking / trust, server touch rules,
  the player's own mechanics, test infrastructure, tools. Coder C does **not** edit `BotBrain`, `BotTeam`, `BotDriver`, `BotService`'s
  planner calls or `tests/MatchSim` unless its task says so. If a lane C task needs a change there, it asks in QUESTIONS.md, or leaves a
  hook and notes it for B.
- **Exception (REBALANCE, human 9:00 PM Nov 28):** Coder C may build bot logic in **new modules** its task names (`BotServe.luau` for T-102, `TeamIntent.luau` for T-097 part 1). In BotBrain it may change only the call sites its task names (`serveTask` / `jumpServePlan`). B stays out of those call sites until C's task is accepted. B owns everything else in the bot files.
- **Empty lane:** Coder C may take lane B's next item only if B hasn't claimed it and it needs no Studio. It never takes an `[A]` item.
- **Claims and STATUS** work as for A / B, with the letter C: `T-### claimed by C @ <time>`, `### T-### — DONE @ sha (Coder C)`.
- **The sim VM is shared** (T-105 part 2, **accepted 6:24 PM PST Nov 29**: two overlapping `--host` sweeps give the alone-run hashes, and the last one out
  stops the VM once). Any coder may use `sim_sweep --host` (or `--gha`). Local sweeps have no cap.

## Testing with the human's character (human, 2026-11-28 7:12 PM PST)
- The human's real input must never reach a test. Before any Studio session that uses or drives the human's character, Coder A turns on the
  client input lock (T-107, `NetDebugClient.InputLock`). The harness drives the character only through InputInject / server debug bridges.
  The lock goes off at the end of the session.
- Sessions that don't need the human's character park it off court by the antenna (R-082) and use spectate / bots-only rows.

## Two Studios on one PC (human 5:2x PM PST Dec 9; T-274, accepted 6:1x PM PST Dec 9)
- The VFX Discord bot keeps a second Studio open (the look-dev place `vfx-compare`). The lanes' game is the local `ProjectNET.rbxl`.
- **Studio MCP:** `list_roblox_studios` (no arguments) lists every open Studio as `{id, name, file, mode, state, persistedToCloud[, placeId, universeId]}`.
  **Every** other Studio tool (`execute_luau`, `get_studio_state`, `start_stop_play`, `get_console_output`, `screen_capture`, `video_capture`,
  `user_keyboard_input`, `user_mouse_input`, `character_navigation`, `script_read`, `search_game_tree`, `inspect_instance`, `save_place`, …)
  takes a **required `studio_id`**; there is no default instance and no select tool. Ids change per Studio launch: never hard-code them.
- **Coder A, every Studio session:** call `list_roblox_studios`, take the id of the entry named `ProjectNET.rbxl`, pass it as `studio_id` to every
  call. No ProjectNET entry → skip the Studio rows and say so in STATUS-A. Never act in, close, edit or save `vfx-compare`. Film tools run with
  `STUDIO_NAME=ProjectNET`; while the bot is filming (its banner in `vfx-compare`), wait before raising ours. `tools/rojo_click.ps1` refuses
  unless exactly one ProjectNET / test spike window (not `vfx-compare`) is open.


## Speed-ups (human 2:40 PM PST Nov 30, T-123)
- **Read less:** finished tasks, closed reviews, old answers and old notes live in `coord/*/archive/` (verbatim). Coders read the TASKS.md
  header (rules + order lines), their item's own section, open reviews, the answers their item cites, the tail of their own STATUS file, and
  the CLAIMS files. Anything older: grep the archive by ID.
- **Commit less:** STATUS goes in the code commit; no sha follow-ups. Claims stay one-line commits.
- **Test what changed, CI tests everything:** once T-123 part 2 lands, pre-commit `check_all` runs every lint / type / build check plus the
  specs the change can reach (and a smoke set); CI runs the full suite on every push. **A red CI on main is a blocker for the coder whose commit
  made it red**; the Architect checks CI on every check-in and writes the R if the coder hasn't noticed.
- **Stop sweeps early only on a pre-declared rule:** once T-123 part 3 lands, phase-standard comparisons use `sim_sweep --early-stop` with the
  margins declared on the command line; a borderline result still runs to 60 × set.
