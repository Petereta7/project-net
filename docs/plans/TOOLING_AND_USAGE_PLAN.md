# Tooling and usage plan: plugins, connectors, and cutting usage (Dec 4 2026)

Three agents wrote this at the human's request (7:10 PM PST Dec 4):
- **Planner:** researched the plan and wrote v1, then v2.
- **Reviewer:** fact-checked each version and argued with the Planner.
- **Ideas:** added ideas, did the usage-optimization research, and checked the tools the human found (Ponytail, RTK, Graphify, OmniRoute, and the "@ThaiEZ" skills).

The Architect wrote the summary below. Appendix A is the Planner's v2, Appendix B the Reviewer's final pass, and Appendix C the Ideas research with its sources.

## Decision (Architect)

**Don't build a plugin or a connector for now.** Every measured problem has a cheaper fix:
- **Most of the usage goes to coders re-reading about 300 KB of coordination files.** They do it on every loop pass, including idle passes. An idle loop runs every 2 minutes and wakes on every Architect commit. Each pass costs about 75k tokens.
- **The duplicate IDs and the STATE overwrite were all the Architect's own mistakes,** not races between clones. A lint check where the Architect commits fixes them; a plugin would not.
- **The repo already has a project `PreToolUse` hook and a git `commit-msg` hook.** A plugin would only duplicate them.
- **Asset uploads can go through Studio MCP `open_cloud_invoke`.** It needs no API key; the human approves the folder once.

## Final order

> **Human decisions, 7:40 PM PST Dec 4:**
> - **No Sonnet:** U5 is dropped; every lane stays on Opus.
> - **Ultra plan:** usage savings are low priority, so the idle gate (U1) moves after G1.
> - **No daily new chat:** U4's fresh-chat habit is dropped.
>
> Everything else stands.


| # | Item | Owner | Notes |
|---|---|---|---|
| 1 | **F1** Move Coder A's clone out of OneDrive (`C:\NET`, HUMAN.md steps) and restart A | Human | This is the top blocker: A has been down for 19 h+. |
| 1 | **F2** New read-only live-report key (`universe-datastores` objects read + list, live universe only) as a separate secret; repoint `live-report.yml` | Human (key), Coder C | It fixes the 403. Don't widen the place-write key. |
| 1 | **U0** Measure first: `tools/iter_report` per lane (tokens, cache-read share, IDLE count), a table in STATUS-C, repeated weekly | Coder C | This is the baseline every saving below is checked against. |
| 2 | **U3** Hot-file budget: STATE ≤ 15 KB (the header plus the newest notes, older notes archived), TASKS header ≤ 20 KB, REVIEWS ≤ 30 KB; a `check_all` **warning** when one is over | Architect (files), Coder C (warning) | **STATE done today** (138 KB → see the commit). |
| 2 | **U2** Reading diet: archive old CURRENT ORDER / live lines from TASKS; keep only open items in REVIEWS; `coder-prompt.md` reads only the tail of each CLAIMS file | Architect (TASKS / REVIEWS), Coder C (prompt) | It should cut about 50k tokens from each coder pass. |
| 2 | **U4** Architect cadence: a 0-token pre-check (`git log` + CI); with nothing new, no commit and back off. After a real review, one STATE commit is allowed, which U1 does not wake on. Reviews of src/tests go to a subagent. Start a fresh Architect chat daily. | Architect, human (daily chat) | Reviewer fix: an unmoved last-reviewed sha would cause re-reviews. |
| 3 | **U1** Idle gate in `coder-loop`: back off after IDLE 2 → 4 → 8 → 15 min. Wake on a whole-file diff of TASKS, REVIEWS, ANSWERS, RUN_REQUESTS, PROTOCOL, `coder-prompt.md`, `CLAIMS-*` or HUMAN.md, or on a failed head check-run on main. Never wake on STATE-only commits. Keep the last-seen sha per lane in `.cache/`. | Coder C; human restarts the loops | This is the largest single saving. Reviewer fix: a wider wake list, and no parsing of "order lines". |
| 4 | **G1** `tools/coord_lint.py` (python3 stdlib), run from a git pre-commit hook (`tools/githooks`, with `core.hooksPath` set in RUN.md), the existing PreToolUse hook (commit and push only), and `coord-lint.yml`. It checks the header keys, that Next-ID counters never go down, and that each new `### X-###` heading is unused anywhere, archives included, and below its counter. It blocks only on a lint verdict; on a crash or timeout it warns and passes, with CI as the backstop. An Architect-owned `coord/architect/LINT_BYPASS` (with a reason) is the escape hatch. | Spec: Architect; build: Coder C | Reviewer fix: no lockout when the lint itself breaks. |
| 5 | **A1** Asset uploads through Studio MCP `open_cloud_invoke` from a folder the human approves; the ids go into `Config.Anim.Smear.Sheets`. **A2** (only if A1 keeps waiting on A): a `workflow_dispatch` upload for files in an Architect manifest (path + sha256), with ids written to the job summary. The workflow never commits; moderation states are handled; an Assets-only key. | Coder A; Coder C (A2) | |
| 5 | **D1** An "Owed picks" block at the top of HUMAN.md, each pick with a default after N days | Architect | |
| 6 | **U5** Pilot Sonnet on lane C (needs the human's OK): at least 15 units of the same task class; compare tokens per unit, major R within 48 h, rework commits and red mains; revert on any major R | Human OK, Coder C | Reviewer fix: a stronger metric. Opus stays on A, B and the Architect. |

**Deferred or dropped:**
- A custom plugin and a remote connector: dropped, see above.
- Cloud lanes for B and C: deferred. They draw on the same usage pool, so they add no capacity.
- A Studio lease: dropped.
- The roblox-dev plugin: skipped; it covers things outside the prototype scope.

**Tools the human found:**

| Tool | Verdict | Why |
|---|---|---|
| Ponytail | Skip | It saves by writing fewer tests. |
| RTK | Skip | Our waste is file reads, not command output. Never use its proxy. |
| Graphify | Skip | It has no Luau support and would spend usage. |
| **OmniRoute** | **Firmly no** | It routes Claude credentials through a third party, which is against Anthropic's terms and puts the account at risk. It also falls back to other models. |
| "@ThaiEZ" skills | Don't buy | The seller couldn't be identified; free versions of three of the skills exist, and none helps the build loop. |

---

## Appendix A: Planner v2


**Main change from v1:** build **no plugin and no connector** for now. The biggest wins are removing wasted usage and making three zero-build fixes.

## 1. Reply to the review

| # | Verdict | What I checked, and the v2 change |
|---|---|---|
| 1 | Agree | STATUS-A is 592 KB, but the coders read only its last 150 lines (16.5 KB). Added: archive it (Coder A, low priority). |
| 2 | Agree | STATE says "human upgraded his plan" (Dec 4), and Nov 26 was a deliberate pause. "Team stops" drops from #1. "Out of credits" (`b5b9005`) still stands, so usage stays the top theme. Measure before building (U0). |
| 3 | **Agree, verified** | `43f53bc` set "Next review ID: R-191" and added R-190. Then `bead08d` added a second `### R-190`, which `32b8152` renumbered. These were sequential self-collisions by the Architect, not races, so the guard must run where the Architect commits. |
| 4 | Agree | One secret is shared with `universe-places:write`. v2 uses a **separate read-only key** (F2). |
| 5 | Agree, verified | The docs confirm `open_cloud_invoke` uploads local files from folders the human approves, with **no key**. The assets belong to the game owner and Open Cloud can't delete them. It becomes the first route for assets. "123" was my narrower pattern; plain "Studio" gives 257–258. |
| 6 | **Agree, verified** | The `.claude/settings.json` PreToolUse hook (`Bash\|PowerShell` → `lune run tools/hook_commit_guard`, T-113) and `tools/setup.luau`'s `commit-msg` hook (T-160) both exist. **The plugin is dropped.** Project hooks need no install step. |
| 7 | **Agree, verified** | `which lune` finds nothing in this cloud; `python3` and `node` are present. The guard is written in python3 stdlib, and the cloud hook fails *closed*. |
| 8 | Agree | Use a git `pre-commit` hook from `tools/githooks/`. The Architect sets `core.hooksPath` in RUN.md step 1, because the clone is fresh every session. |
| 9 | **Agree** | `c173138` would have tripped the shrink rule, and the real overwrite *grew* the file. New rules: required header keys, Next-ID counters never go down, and each new `### X-###` heading must be unused anywhere (including archives) and below its counter. No size warning on commit; the size budget moves to U3. |
| 10 | Agree | Add `coord-lint.yml` on `paths: coord/**, docs/**`. It's a separate check, and a red run there is the Architect's to fix, not the coders' red main. |
| 11 | Agree | `coord/hosts` is human-owned, and the pointer skills are dropped. |
| 12 | Agree on all (a)–(f), checked against the files | Ids go into `Config.Anim.Smear.Sheets`, committed by a coder. The workflow never commits; a `GITHUB_TOKEN` push wouldn't run CI. The allow-list is an Architect manifest of path + sha256. Inputs pass through `env:`. |
| 13 | Agree | The cloud lanes are deferred: they add no usage capacity, and `lane_host` keys on `COMPUTERNAME`. |
| 14 | Agree | Use a HUMAN.md "Owed picks" block plus defaults, not a page (Q3). |
| 15 | **Agree** | Fixing A's clone is step 0. |
| 16–18 | Agree | Adopted below, including the test for a missing tool and the median pick age. |

**Claims from the Ideas agent that I verified:**
- `coder-loop.ps1` l.193: IDLE waits a fixed 120 s (`$IdleSleep`) and wakes on `git log --grep="^architect"`, so **any** Architect commit wakes it.
- 257 of 719 Architect commits touch only STATE and/or TASKS. Ideas counted 225 with a narrower rule.
- `coder-prompt.md` step 3 reads: the TASKS header (134 KB), REVIEWS (52 KB), the three CLAIMS files (93 KB), the STATUS tail (16.5 KB) and PROTOCOL (11.5 KB). That is **≈307 KB ≈ 75k tokens** before any work starts.
- `tools/iter_report.luau` exists, and `tests/IterLog.luau` l.150–154 records input, output, cache-read and cache-write tokens. `logs/` is gitignored, so it lives only on the PC; it isn't in this clone.
- The loop passes no `--model` (l.85).
- The [costs page](https://code.claude.com/docs/en/costs.md) confirms that session-scoped scheduled tasks "send your full context each time". It also says "Sonnet handles most coding tasks well". `/usage` has "Loops" and attribution rows.

## 2. Revised ranked plan

### Phase 0: zero-build fixes (today)

| # | What | Owner | Effort | Acceptance | Benefit |
|---|---|---|---|---|---|
| F1 | Move Coder A's clone out of OneDrive to `C:\NET` (HUMAN.md steps), restart A, and say "A is back" in chat | Human | 15 min | A commits again; R-190 and R-193 close and the T-173 flip runs | Unblocks Studio rows that have waited 19 h+ |
| F2 | Create a new read-only key: `universe-datastores` objects read + list, live universe only, in secret `ROBLOX_LIVE_READ_KEY`. Repoint `live-report.yml` to it | Human (key); Coder C (workflow) | 5 min + S | The next scheduled run reads ≥1 match, or reports "0 matches" for a real reason | Fixes 6 of 9 failing runs and keeps the place-write key narrow |
| U0 | **Measure first:** run `lune run tools/iter_report` and pull per-lane IDLE counts, tokens and cache-read share from the jsonl. Commit the table to STATUS-C. Repeat weekly | Coder C (it's on the PC); human checks `/usage` Loops | S | A baseline table exists before U1–U4 land | Makes every saving below checkable |

### Phase 1: cut usage without losing quality (this week)

| # | What | Owner | Effort | Acceptance | Expected saving |
|---|---|---|---|---|---|
| U1 | **Idle gate in `coder-loop.ps1` and `.sh`:** IDLE backs off 2 → 4 → 8 → 15 min. Wake only when origin/main changed TASKS' order or lane lines, REVIEWS, ANSWERS or RUN_REQUESTS (`git diff --quiet`, 0 tokens). STATE-only commits don't wake. Always run at least once every 15 min | Coder C; human restarts the loops | S | Dry-run log: a STATE-only Architect commit causes no iteration, and a new TASKS lane line causes one within 60 s | Largest single cut. Each idle iteration costs ≈75k tokens. Confirm with U0 |
| U2 | **Reading diet ≈ 25k tokens:** move old CURRENT ORDER and live lines to `archive/TASKS-order-log.md`, keeping the newest order line. Split REVIEWS into OPEN only. The prompt reads the last 15 lines of each CLAIMS file | Architect (TASKS, REVIEWS); Coder C (`coder-prompt.md`) | S | Step-3 reads ≤ 100 KB, measured with `wc -c`; next week's R-count per task is no worse than U0's | ≈50k tokens per coder iteration |
| U3 | **Hot-file budget:** STATE ≤ 10 KB (header plus the last 3 notes; the rest goes to the archive). RUN.md reads only the header. A `check_all`/`coord_lint` **warning** fires when TASKS header > 20 KB, REVIEWS > 30 KB or STATE > 15 KB | Architect (docs); Coder C (warning) | S | All three are under budget; the warning trips on a test fixture | ≈30k tokens per Architect run |
| U4 | **Architect cadence:** a 0-token pre-check (`git log <last>..origin/main -- src tests coord/coder coord/HUMAN.md`, plus CI). With nothing new: no commit, and back off 15 → 30 min. Put src/tests reviews in an **Opus subagent** that returns ≤15 lines. **Start a fresh Architect session daily.** While the live chain runs, the hourly task only checks that the chain is alive. No pointer-only commits | Architect (RUN.md, handbook 09); human (daily new chat) | S | One day of logs: commits per day fall by ≥30 %, and every src/tests commit still gets a review entry | Ends the chain growing without limit; ≈36 % fewer coder wake-ups |
| U5 | **Model pilot:** `-Model sonnet` for lane C only, for 2 days. Keep A, B and the Architect on Opus. Never switch model mid-session (separate caches) | Human (OK); Coder C (loop param) | S | Lane C's first-try `check_all` pass rate and R per commit stay within 10 % of U0, or revert | Medium. The quality risk is why it's a pilot |

### Phase 2: guards and tooling (after Phase 1)

| # | What | Owner | Effort | Acceptance | Benefit |
|---|---|---|---|---|---|
| G1 | **`tools/coord_lint.py`** (python3 stdlib), run from three places: (1) a `tools/githooks/pre-commit` hook, (2) the `.claude/settings.json` PreToolUse hook, which fails closed in the cloud (`python3 … \|\| exit 2`), and (3) `coord-lint.yml`. Rules as in point 9. On Windows without python, the hook skips with a warning and CI stays the backstop | Spec: Architect; build: Coder C | M | **Run in the Architect cloud env:** (a) a sequential reuse of R-190 is blocked; (b) a commit made inside a script (`sh -c 'git commit…'`) is blocked by the pre-commit hook; (c) the `c173138`-style archive shrink passes; (d) `cp TASKS.md STATE.md` is blocked; (e) with python missing, the documented skip happens | Stops the 5 self-collisions and the overwrite pattern |
| A1 | **Assets, route 1:** A uploads through Studio MCP `open_cloud_invoke` from a folder the human approves, then puts the ids in `Config.Anim.Smear.Sheets` | Human (approve the folder once); Coder A | S | `test_frame_order_2x2.png` gets an id; a ParticleEmitter shows the frames in order 1 2 / 3 4 | T-170 unblocked with no key |
| A2 | **Route 2, only if A1 keeps waiting on A:** `asset-upload.yml`, `workflow_dispatch`. It uploads only files in the Architect's `docs/art/ASSETS.md` manifest (path + sha256) as `Image`, polls the operation, and posts the ids to the job summary. It never commits. Pending or Rejected moderation writes no id. Inputs go through `env:`. Separate Assets-only key | Coder C; human creates the key | S–M | A Rejected or Pending result writes no id; `../`, symlinks and unlisted files fail; the key prefix appears in no log; the coder's Config commit runs CI | Asset uploads no longer depend on the PC |
| D1 | "Owed picks" block at the top of HUMAN.md: option, capture link, and default-after-N-days | Architect | S | Median age of owed picks drops from today's (≈40 h) | Unblocks sign-off |

**Deferred or dropped:**
- **Plugin:** dropped. Project hooks do the same job with no install.
- **Remote connector:** dropped. GitHub Actions plus `gh api` covers it.
- **Cloud lanes:** deferred until U0 shows real gaps from the PC being off.
- **Studio lease:** dropped.
- **Possible later experiment:** a Luau LSP for code navigation, only if U0 shows exploration reads are a big share.

## 3. Tools and skills verdicts

| Tool | Verdict | Why |
|---|---|---|
| **Ponytail** (prompt skill) | **Skip** | Its savings come from writing less code and fewer tests. That conflicts with our table, mutation and Studio rows. At most, borrow its "does the code already do this?" check into `coder-prompt.md`. |
| **RTK** (Bash output compressor, plus an optional proxy) | **Skip** | Our waste is *file reads* and idle runs, and its hook only touches Bash. `check_all` is already quiet. A hook that rewrites every Bash call in unattended Windows loops is a new failure mode. Never use `rtk-proxy`. |
| **Graphify** (code graph) | **Skip** | No Luau support, and its LLM pass over 2 MB of coord markdown would spend the very usage we're trying to save. |
| **OmniRoute** (multi-provider gateway) | **No, firmly** | It falls back to other models when the limit hits, which loses quality. It also intermediates Claude credentials, which Anthropic's [legal page](https://code.claude.com/docs/en/legal-and-compliance.md) rules out. That puts the account at risk. |
| **"@ThaiEZ" skills** (chief-of-staff, marketing-psychology, last30days, anatomy, teach) | **Don't buy** | I couldn't identify a seller by that name. Free MIT versions of three of them exist, and none helps the build loop. last30days is acceptable only in a separate human chat, never in coder or Architect sessions: it brings in untrusted social posts and asks for X cookies. |
| **roblox-dev** plugin | **Skip** | Covers anti-exploit, DataStores and UI, all outside the prototype scope. |
| Studio MCP `open_cloud_invoke` / `upload_image` | **Use** (A1) | It already exists, needs no key, and the human approves which folder it can upload from. |

**Caution on all four repos:** the star counts shown (85k–199k) are implausibly high. Treat these repos as unvetted.

## 4. Questions for the human

1. Can you do F1 now: move A's clone to `C:\NET` and restart A? It's the top blocker.
2. Is it OK to pilot Sonnet on lane C only for 2 days, with an automatic revert if quality drops (U5)?
3. Can owed feel picks take their stated default after 3 days without an answer (D1)?

---

## Appendix B: Reviewer's final pass on v2

# Reviewer, final round (v2)

**Signed off:** I now agree with dropping the plugin and connector, with F1, F2, U0, U2, U3, A1 and then A2 (the workflow never commits), D1, deferring cloud lanes, and the tool verdicts.

**Still wrong or risky**
1. **U1: yes, a real task can wait up to 15 min.** The wake list misses another lane releasing a claim (the empty-lane rule), HUMAN.md lines aimed at coders, and a red CI on main. **Fix:**
   - Wake on any whole-file diff of TASKS, REVIEWS, ANSWERS, RUN_REQUESTS, PROTOCOL, `coder-prompt.md`, `CLAIMS-*` or HUMAN.md, or on a failed head check-run.
   - Don't parse "order lines".
   - Keep the last-seen sha in `.cache/`.
2. **U4: an unmoved last-reviewed sha means the same commits get reviewed again.** **Fix:** skip the commit only when the pre-check finds nothing. After a real review, allow a one-line STATE commit, which U1 won't wake on, or push a ref such as `refs/architect/reviewed`.
3. **U5's metric can't detect a change.** About 20 units, rare R findings that lag by up to a day, the easiest task class, a `check_all` pass the guard forces, and no token measure. **Fix:**
   - Need at least 15 units of the same class.
   - Compare tokens per unit, major R within 48 h, rework commits and red-main count.
   - Revert on any major R.
4. **G1 can lock the Architect out.** `|| exit 2` also blocks when the lint itself crashes. The Architect can't fix the Coder-owned `coord_lint.py`, and the coders may be offline. **Fix:**
   - Gate only commit and push.
   - Block only on a lint verdict (exit 1).
   - On a crash or timeout, warn and pass, with CI as the backstop.
   - Add an Architect-owned `coord/architect/LINT_BYPASS` that logs a reason.

**Final order**
1. F1, F2, U0
2. U3, U2, U4 (fixed)
3. U1 (wider wake list)
4. G1 (fail open on a crash)
5. A1 (then A2), D1
6. U5 (stronger metric)

---

## Appendix C: Ideas agent (usage research, tools and skills, sources)


Repo at `fcf0504`, measured Dec 5. Token figures assume about 4 bytes per token. They are estimates, not counts.

## 0. What I measured

| Item | Measured | Why it matters |
|---|---|---|
| **Coder reading diet, per iteration** (`tools/coder-prompt.md` step 3) | TASKS.md down to the first `---` is **134 KB**. **60 KB** of that is 61 old "CURRENT ORDER" and "live" lines going back to Nov 30. Other reads: REVIEWS.md 52 KB; the three CLAIMS files, read whole, **93 KB** (117 claim lines in A alone); STATUS tail 16 KB; PROTOCOL 11.5 KB | About **310 KB ≈ 75–80k tokens** are read before any work starts. Roughly 150 KB of it is dead history. |
| **Idle coder loop** (`coder-loop.ps1` l.193) | On IDLE it waits a **fixed 120 s** with no backoff, and wakes early on **any** commit whose subject starts with `architect` | An idle lane can start a full Claude iteration every 2 minutes, around 30 an hour, and each one pays the reading diet above. |
| **Architect commits** | 719 in 10 days, about 70 a day. **225 (31 %) touch only STATE.md and/or TASKS.md**, i.e. bookkeeping. 662 of them edit STATE.md | Every one of these wakes all idle coders. |
| **Architect per run** | STATE.md is 138 KB, about 34k tokens, read whole (RUN.md step 2). The 5-minute chain runs through `send_later` **inside one long session** | Anthropic's docs: a session-scoped scheduled task "fires… even while the session is idle, sending your full context each time" ([costs](https://code.claude.com/docs/en/costs.md#why-usage-climbs-in-a-long-session)). |
| **Output** | `check_all` already prints only result lines and writes the full logs to `.cache/checks/`. A full CI `checks` log is **420 KB** (2,774 PASS lines) | Output trimming is mostly done. The remaining risk is someone reading a raw CI log. |
| **Metrics already exist** | `logs/iterations-<lane>.jsonl` (T-125) records input, output, cache-read and cache-write tokens per iteration. `tools/iter_report` summarizes it | **I found no sign in the repo that anyone has read these numbers.** Run `lune run tools/iter_report` on the PC first, before tuning anything. |

## B. Usage optimizations, ranked by savings against risk to quality

| # | Change | Est. saving | Quality risk | Who |
|---|---|---|---|---|
| 1 | **Zero-token idle gate in `coder-loop.ps1`.** After IDLE, back off 2 → 4 → 8 → 15 min. Wake only when origin/main changed the order or lane lines in `TASKS.md`, `REVIEWS.md`, `ANSWERS.md` or `RUN_REQUESTS.md` (a `git diff --quiet` check in PowerShell, which costs no tokens). Don't wake on STATE-only commits. | Largest, probably 30–60 % of coder usage on idle-heavy days. The jsonl can confirm it | None. Same work, fewer empty runs | Coder C builds it, the human restarts the loops |
| 2 | **Cut the reading diet to about 25k tokens.** Move the old CURRENT ORDER and live lines to `archive/TASKS-order-log.md` and keep only the newest order line in the header. The prompt reads `grep -v` of released claims, or just the last 15 lines of each CLAIMS file. Split REVIEWS.md into OPEN only, with a 1-line index | About 50k tokens × every iteration (about 150+ a day) | Low. The archives stay greppable, as T-123 already set up | Architect (TASKS, REVIEWS), Coders (`coder-prompt.md`) |
| 3 | **Fix the Architect cadence.** (a) Every check-in runs a **cheap pre-check first**: `git log <last>..origin/main -- src tests coord/coder coord/HUMAN.md`, plus the CI state. If both are unchanged, write one line, make no commit, and schedule the next check-in using the 15/30-minute backoff that handbook 09 already defines. (b) **Delegate the actual review to a subagent**, so the long-lived session only collects a 10-line verdict ([costs: delegate verbose ops](https://code.claude.com/docs/en/costs.md#delegate-verbose-operations-to-subagents)). (c) Have the human **start a fresh Architect chat every day**, because a long session re-sends its whole history on every turn. (d) While the chain is running, the hourly run only checks that the chain is alive; it does not do a second review of the same range. STATE notes show it often re-covers ranges the check-in already reviewed ("the 4:59 live check-in had covered…") | Large. This stops the Architect lane from growing without bound | Low, provided Opus still does every src/tests review | Architect (handbook 09, RUN.md), human (scheduled tasks, daily new chat) |
| 4 | **STATE.md as a hot file of 10 KB or less.** Keep the header plus the last 3 notes, and move the rest to `archive/STATE-notes-*.md`. This is the same as the Planner's proposal, so I back it. Also, **don't commit a STATE pointer alone**: put it in the next substantive commit, or commit at most hourly | About 30k tokens per Architect run, and 225 fewer coder wake-ups | Low | Architect |
| 5 | **Model per lane, fixed per session.** Coders currently pass no `--model`, so they run on the account default. Proposal: `--model sonnet` for lane C (tools) and STANDBY test-writing, Opus for A and B (bot-brain math, Studio judgment), Opus for Architect reviews, and Sonnet for check-in pre-checks or subagents. Anthropic: "Sonnet handles most coding tasks well… Reserve Opus for complex architectural decisions" ([costs](https://code.claude.com/docs/en/costs.md#choose-the-right-model)). Never switch model mid-session, because each model has its own cache ([prompt caching](https://code.claude.com/docs/en/prompt-caching.md#switching-models)) | Medium | **Medium.** Pilot on lane C for 2 days and compare the R-count per commit and first-try `check_all` pass rate from the jsonl before widening | Human (OKs it), Coder C (adds a `-Model` param to the loop) |
| 6 | **Effort.** Opus/Sonnet 5.5 already default to `medium` ([model-config](https://code.claude.com/docs/en/model-config.md)). Leave the coders at medium. Pass `--effort low` only for the cheap pre-check or IDLE detection, and `high` for design reviews. On these models changing effort keeps the cache | Small to medium | Low | Architect, Coders |
| 7 | **Caching habits.** Keep the start of `coder-prompt.md` byte-stable, with no timestamps or variable text near the top; the lane header is already constant. Sequential sessions share the cached prefix only when the startup git snapshot matches ([cache scope](https://code.claude.com/docs/en/prompt-caching.md#cache-scope)), so the many commits wipe out cross-iteration cache hits. That is one more reason to read less rather than hope for cache. Check `cache_read` against `cache_creation` in the jsonl | Indirect | None | Coders |
| 8 | **Output hygiene.** Read CI only through `tools/ci_failures` or `gh run view --log-failed \| tail -80`, never the 420 KB log. Long `sim_sweep` runs print summary lines only, as `check_all` already does. Bash output over 30k chars spills to a file anyway ([blog](https://claude.com/blog/maximizing-the-value-of-your-claude-code-sessions)) | Small | None | Architect, Coders |
| 9 | **Iteration size.** Keep one task per iteration, because it keeps context small and is good for quality. Once #2 lands, the fixed overhead per iteration is small enough that batching isn't worth it. Exception: let a lane fold a claim plus a ≤20-line minor R into one iteration (PROTOCOL already allows "a batch of related review fixes") | Small | Low | Architect |
| 10 | **Review batching.** The Architect reviews per check-in, not per commit. It skips coord-only and claim commits (196 claim commits in 10 days) | Folded into #3 | Low | Architect |

**Order of work:** first #1, #2 and #4, which are pure waste removal with no quality cost. Then #3. Then pilot #5 with real numbers. Before and after each change, the human runs `/usage` on the PC; its attribution and "Loops" rows are built for this ([costs](https://code.claude.com/docs/en/costs.md#plan-usage-breakdown)).

## A. Ideas the plan missed (5)

1. **Idle gate (B#1) instead of `/net-coord:checkin` as the first build.** *Pain:* idle coders re-reading 80k tokens every 2 minutes. *Effort:* S, about 30 lines of PowerShell plus the `.sh` twin. *Risk:* a missed wake. Mitigation: always run at least every 15 minutes. *Why it beats the plan:* the plan aims at the Architect's reads, but there are three coder loops and they fire far more often. It needs no plugin install on Windows or in the cloud.
2. **Hot-file size budget as a WARN line in `check_all`**, the same pattern as the flag ledger: `[check_all] coord budget: TASKS header 134 KB > 20 KB`. *Pain:* the archives exist but nothing keeps the hot files small, so TASKS grew back to 134 KB after T-123. *Effort:* S. *Risk:* none, because it is a warning only. *Versus the plan:* it generalizes plan item A(b)'s STATE-only guard to every hot file, without a push-blocking hook that could brick commits on Windows.
3. **Architect review through a subagent (B#3b).** *Pain:* the long-lived check-in session's context grows with every review. *Effort:* S, a handbook edit. *Risk:* the subagent lacks history. Mitigation: pass it the diff range, the task ID and the checklist path. *Versus the plan:* it costs nothing and needs no plugin.
4. **Habit: no bookkeeping-only Architect commits** (B#4). *Pain:* 31 % of Architect commits change only a pointer, and each one wakes coders and causes rebase conflicts. *Effort:* zero. *Versus the plan:* it is complementary, and it also reduces the ID races in pain #5.
5. **Habit: measure before building.** `tools/iter_report` already has per-lane, per-day token numbers. The human pastes its output, or a weekly summary, into HUMAN.md so the Architect can see the effect of each change. *Effort:* 5 min a week. *Why:* every saving figure above, mine and the Planner's, is unverified until then.

I'd deprioritize the plan's thin protocol skills, A(c). Skills load on demand and cost little, but they also save little, because the prompt already points at the handbook.

## C. Tools and skills the human found

*Note:* `gh api` returned 403 for these four repos ("GitHub access… not enabled for this session"), so the facts below come from fetching the public github.com pages. Last-commit dates were not visible there. The star counts are as the pages display them; they are unusually high and I couldn't verify them.

| Tool | What it is | For us | Risks | Verdict |
|---|---|---|---|---|
| **Ponytail** ([repo](https://github.com/DietrichGebert/ponytail)) | MIT. A prompt-only skill or AGENTS.md that makes the agent "think like the laziest senior dev": a ladder of "is this code needed?" checks, plus `/ponytail-review`. It reports its own benchmark of "-45 % tokens". Not a proxy. About 199k stars, 156 issues | Its savings come from **writing less code**, and our protocol deliberately asks for table tests, mutation rows and Studio rows. It would fight the Architect's checklist, and `/ponytail-review` duplicates the Architect | Low security risk (local prompt). Quality risk: it trims tests. Windows not documented | **Skip.** At most, borrow its "does the codebase already do this?" rung for the coder prompt |
| **RTK** ([repo](https://github.com/rtk-ai/rtk)) | Apache-2.0 Rust CLI. A PreToolUse hook rewrites Bash commands (`git status` → `rtk git status`) and compresses their output ("60–90 %"). The separate `rtk-proxy` is BUSL and sits between the agent and the API. Telemetry is opt-in. winget install. About 85k stars, 902 issues | Our big commands are already quiet (`check_all`), and RTK has no Lune filters. Its own README says the savings "dilute" across the total bill. Our real waste is *file reads*, which its hook doesn't touch (Bash only) | A hook that rewrites every Bash call in unattended `--permission-mode auto` Windows loops is a new failure mode, and it would hide lines the STATUS must quote. **rtk-proxy:** don't route subscription traffic through it | **Skip** for now. Reconsider the CLI only if the jsonl shows git or diff output is a big share |
| **Graphify** ([repo](https://github.com/Graphify-Labs/graphify)) | MIT/Apache. A tree-sitter knowledge graph of the code, plus an LLM "semantic pass" over docs. No telemetry. Windows supported. About 157k stars, 837 issues | **Luau isn't listed** among its ~40 languages, and our 2 MB of coord markdown would go through the LLM pass, which spends our usage to build the graph. `luau-lsp` and a code-intelligence plugin are Anthropic's recommended path for navigation ([costs](https://code.claude.com/docs/en/costs.md#install-code-intelligence-plugins-for-typed-languages)) | The doc pass sends content to whichever LLM is configured, and Kimi routes to servers in China. Optional hosted MCP | **Skip** |
| **OmniRoute** ([repo](https://github.com/diegosouzapw/OmniRoute)) | MIT. A local AI gateway: one endpoint, "375 providers", with a "Subscription → API → Cheap → Free" fallback cascade. `omniroute run claude` launches Claude Code through it, and it stores provider credentials (AES-GCM). About 91k stars, 341 issues | It would quietly send our code to other providers when the Claude limit hits. That defeats "keep quality". The code itself is public, but the agent's context also carries prompts and tool output | **Terms:** Anthropic says OAuth is "intended exclusively" for "ordinary use of Claude Code and other native Anthropic applications", and that third parties "may not collect, store, or intermediate Claude.ai credentials" ([legal](https://code.claude.com/docs/en/legal-and-compliance.md); [The Register](https://www.theregister.com/2026/02/20/anthropic_clarifies_ban_third_party_claude_access)). Gateways can also strip cache markers ([prompt caching](https://code.claude.com/docs/en/prompt-caching.md#where-the-cache-lives)) | **Skip, firmly.** It puts the human's account at risk |
| **"@ThaiEZ" skills** | I **could not identify a seller "ThaiEZ"**. Searches found only an unrelated Thai skills repo ([PiNocPie](https://raw.githubusercontent.com/PiNocPie/thai-claude-skills/3c9a095e99bc8a8437d61bef537f99c69db2d581/README.md)) that lists none of these names. Free skills with the same names exist: **chief-of-staff**, a founder-to-C-suite routing advisor ([alirezarezvani](https://alirezarezvani.github.io/claude-skills/skills/c-level-advisor/chief-of-staff)); **marketing-psychology**, persuasion models for marketing ([coreyhaines31](https://skills.sh/coreyhaines31/marketingskills/marketing-psychology)); **last30days**, a Reddit/X/YouTube/HN "last 30 days" research report (MIT, Python 3.12, optional X cookies; [mvanhorn](https://claudeskills.info/skills/mvanhorn/last30days-skill/last30days/)). **anatomy** and **teach**: not identified | None of them helps the build loop. last30days could be a one-off for the *human* ("what do Roblox volleyball players complain about"), run in a separate chat | Paying for repackaged MIT skills. last30days pulls untrusted social posts into the agent's context (prompt-injection risk) and asks for X session cookies | **Skip** for the team. Possibly **try carefully**: last30days, human-only, never in coder or Architect sessions |

## Sources
- Anthropic: [Manage costs](https://code.claude.com/docs/en/costs.md) · [Prompt caching in Claude Code](https://code.claude.com/docs/en/prompt-caching.md) · [Model config / effort](https://code.claude.com/docs/en/model-config.md) · [Legal and compliance](https://code.claude.com/docs/en/legal-and-compliance.md) · [Maximizing your Claude Code sessions](https://claude.com/blog/maximizing-the-value-of-your-claude-code-sessions)
- Press coverage: [The Register on third-party harnesses](https://www.theregister.com/2026/02/20/anthropic_clarifies_ban_third_party_claude_access) (headline from search only; the quoted wording comes from Anthropic's legal page). I found practitioner write-ups ([KDnuggets](https://kdnuggets.com/7-practical-ways-to-reduce-claude-code-token-usage), [Composio](https://composio.dev/content/ways-to-cut-token-consumption-in-claude-code)) but didn't read them, and nothing above relies on them.
- Repos: [ponytail](https://github.com/DietrichGebert/ponytail) · [rtk](https://github.com/rtk-ai/rtk) · [graphify](https://github.com/Graphify-Labs/graphify) · [OmniRoute](https://github.com/diegosouzapw/OmniRoute)
- Repo evidence: `tools/coder-loop.ps1` l.85, 120–127 and 193 · `tools/coder-prompt.md` step 3 · `docs/handbook/09-architect-review.md` · `tests/IterLog.luau` l.139–154
