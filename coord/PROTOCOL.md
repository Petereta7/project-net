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
| `coord/coder/STATUS.md` | Coder | Task completion reports, review-fix reports, check results |
| `coord/coder/QUESTIONS.md` | Coder | Questions / proposals / blockers for the Architect |
| `coord/architect/RUN_REQUESTS.md` | Architect | Diagnostic commands for the Coder to run (`X-###`) |
| `coord/coder/RUN_RESULTS.md` | Coder | Output of those commands |
| `coord/HUMAN.md` | anyone (append only) | Things only the human can do; human feel-test notes |
| `coord/STOP` | Human | If this file exists, both loops exit immediately |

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
5. Commit with message `T-###: summary` or `R-###: summary`. Append the report to STATUS.md.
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

## Rules for both
- Pull before you read, pull before you push. Never force-push. Never rewrite history.
- Small commits. Each one should build.
- No secrets in the repo (no API keys, no cookies, no .ROBLOSECURITY).
- If the two roles disagree twice on the same point, write it to HUMAN.md and let the human decide.
