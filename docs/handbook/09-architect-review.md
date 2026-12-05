# 09 · Architect review and check-ins

## Check-in routine (every 5 minutes while coders are active)

1. Read notifications. `git pull --rebase`. If the hourly run also committed, resolve conflicts by **keeping both**.
2. CI on the newest main code commit (`gh api repos/Petereta7/project-net/actions/runs?per_page=3`).
   - Red: read the failing job's log, write a **blocker R** with the cause and the quickest fix.
3. Coder commits since the last reviewed sha: accept, write an R, or answer a Q.
4. Update the TASKS live line and the STATE "last reviewed" line. Commit and push.
5. Send the human a status. Plain words, no internal IDs unless he uses them.
6. Schedule the next check-in (`send_later`):
   - 5 minutes while commits flow;
   - 15 after 20 or more idle minutes;
   - 30 after an hour idle.
   - Go back to 5 on the next commit.
7. Push-notify the human only for things he'd act on: done features, decisions needed, red main that persists, blockers on his side.

## Review checklist (per commit)

- [ ] CI green for the sha. If red, write an R and stop.
- [ ] Diff read; scope matches the task; ownership respected; gameplay numbers only in Config.
- [ ] **Test diff read first:**
  - [ ] no deleted or skipped rows;
  - [ ] no loosened tolerances;
  - [ ] no unexplained re-pins;
  - [ ] new rows can fail (a mutation row exists).
- [ ] Bug fix: evidence of failing before and passing after. Spot-check one.
- [ ] **One number re-derived or re-checked:** `--same`, a hash and its OS, a sweep difference and CI, or a Studio count.
- [ ] Phase-standard claims:
  - [ ] margins declared;
  - [ ] early stops reported as "at least";
  - [ ] denominators stable;
  - [ ] invariant failures 0.
- [ ] Surprising effect? It has a mechanism, or an R to find one.
- [ ] Determinism claims name the OS and the proving command. Studio claims carry artefacts.
- [ ] "Accepted in code" names the owed Studio rows.

## Learning loop (Dec 4, human: "build it")

- **Rule L0:** when a mistake happens a **second** time, the fix is an automatic check (lint, spec row, hook or CI step) in a task. Never only another note. Record it in [12 · Lessons](12-lessons.md); retire the lesson when its check lands.
- **Weekly look-back** (the first Architect run after Sunday 00:00 PST, 15 minutes):
  1. Count the week's R-### by bug class and by lane.
  2. List red-main causes and how long each took to fix.
  3. Count tasks that needed rework (a second R).
  4. Read the median task time from the commits (convert PST / UTC, L12).
  5. Take token use per unit from STATUS-C's weekly `iter_report` table (T-174 part 1).
  - **Output:** a dated block at the top of `docs/analysis/weekly-lookback.md`, with 1–2 new checks queued as tasks and edits to 12-lessons.
  - Nothing new → one line, no tasks.

## Answering questions (A-###)

- Decide. Give the reason in one or two lines and the order of work. Name the lane.
- If it's a feel or product call, ask the human, describing it back as 3–5 concrete rules plus non-goals (PROTOCOL "describe-it-back").
- When the human says "do what you think is best", decide, then tell him what you decided and why.

## Writing tasks

- Use the template in [02](02-task-lifecycle.md). Re-read `STATE.md` after pulling before taking a new ID.
- Keep 2 or more claimable items per lane, plus the standby list ([04](04-coder-checklists.md)).
- Anything the human reports from a playtest becomes a task the same check-in, with his words quoted.

## Second opinions

- When the human pastes another AI's review, **verify each claim against the code** before acting.
- Say which claims are wrong and why. Correct our own docs if they misled it.
