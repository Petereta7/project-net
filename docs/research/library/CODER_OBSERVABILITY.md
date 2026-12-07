# Coder observability: knowing what each coder lane is doing, and why it stopped

Researched 8:20–8:55 AM PST Dec 7 2026 (Architect, master prompt from the human). Four parallel research passes: Claude Code's
own signals (official docs), long-job monitoring practice (SRE / workflow engines / cron monitors / CI), agent-system practice
(OpenHands, SWE-agent, Copilot coding agent, Devin, Cursor, Aider, Anthropic engineering posts), and an audit of our own
tooling and every past "is the coder dead?" episode. Tasks: **T-240** (parts 0–4). Owner: Architect (docs/**).

**The human's request (verbatim, 8:4x AM Dec 7):** "do research on proper debugging and progress tracking techniques, we
shouldn't be confused as to why something is down more often than not when we've suspected that a coder has been down it's
just been working really hard on a very long task and situations like these. When is working on an easy task. It's like the
boy who cried wolf we should be able to know at all the time that the [coder] is doing whether it's working or not it's not
working. We should know why it's not working without me having to physically look at the terminal"

> **HUMAN RULE, 9:43 AM PST Dec 7 (binding, replaces the parts of §6 / §7 below that kill or watch for silence): "No deadman
> switch no kill switch ever."** Nothing of ours kills, aborts or times out a coder's claude call or anything it runs (no
> stuck-call kill, no kill-before-restart, no `taskkill` on a lane move, no `MCP_TOOL_TIMEOUT`); timeouts we set only lengthen
> Claude Code's own cut-offs. No external ping service, and nothing acts or alerts automatically on a missing heartbeat: a stale
> status is shown as "last updated HH:MM", information only. STALLED is a reported state with its evidence, never an action.
> Restarting a loop whose process is already gone is allowed. Decision record: `coord/architect/ANSWERS.md` A-236.

---

## 0. Bottom line

1. **We watch the wrong signal.** The only thing the Architect (in the cloud) and the human's phone can see is git: claims,
   commits, CI. A commit arrives at most every 1–4 hours and only at the end of a unit of work. An idle lane, a lane waiting
   out a usage limit, a lane in a 3-hour sweep, a lane holding unpushed commits and a dead lane all look the same: silence.
   Every mature monitoring system separates **"is the process alive?"** from **"is the work moving?"** and answers the second
   from signals the work itself produces. We have neither remotely.
2. **The data exists, but only on the PC.** The loop already writes a heartbeat (T-190), per-iteration records (T-125), a
   watchdog log and loop logs, all in git-ignored `.cache/` and `logs/`. The watchdog's one remote path (a HUMAN.md commit) has
   never fired. Fix the **transport** first: publish a machine-written status per lane where the cloud can read it.
3. **Claude Code already emits the right live signals; we throw them away.** The loop runs `claude -p --output-format json`,
   which prints nothing until the call ends. With `--output-format stream-json --verbose` the wrapper sees every tool call as
   it starts, a **`tool_progress` heartbeat every 30 s while a tool runs** ("so you can distinguish a long-running call from a
   stalled session"), API retries, rate-limit events with the reset time, compaction, and a final `result` with a named
   `terminal_reason`. Hooks (`PreToolUse`, `PostToolUse`, `StopFailure`, …) give the same facts in a form the model can't skip.
4. **Status must be written by the harness, never the model.** A model can't report its own hang, crash, API stall or usage
   limit (it isn't running then), and agents measurably mis-report completion. The model's STATUS stays as the *why*.
5. **"Stuck" must depend on what the lane is doing.** A test run with CPU moving is working at minute 40; a model turn with
   no events and no CPU for 20 min is not. Budgets come from each step type's own history (p95), alarms need two
   consecutive bad checks, and only states a human must act on reach the phone.
6. **Two findings that may explain past "stalls" on their own** (to verify on the PC, T-240 part 0):
   - In `-p` mode a foreground Bash command that hits its timeout (**2 min default, 10 min max**) is **moved to the
     background**, and a background command in a text-prompt `-p` run is **stopped after 10 minutes**. Our `check_all` runs
     p50 3–9 min, max 36 min; sweeps run hours. C's STATUS (T-236 part C) reports "a first run stalled in the test step (no
     output for 30 min, killed by the shell's limit)".
   - The watchdog (T-190) kills **every** claude call older than 60 min, whatever it is doing (`tests/Watchdog.luau`
     `StuckCall` 3600). Legitimate iterations run 1–4 h (sweeps 2.5 h, check_all up to 36 min, several per unit).
7. **Today's example (Dec 7):** C committed A-232 at **06:18 PST** but pushed it at **08:47**, together with its T-239 claim.
   The Architect saw "C silent since 4:58" and push-notified the human at 8:16. C was working; its work was 2.5 h unpushed.
   A published lane status ("C: WORKING, step check_all, last commit 06:18 unpushed") would have prevented the false alarm.

---

## 1. Our evidence: what the silences turned out to be

From the audit of `coord/architect/STATE.md` notes and archives, `coord/HUMAN.md`, STATUS / QUESTIONS files (Nov 24 – Dec 7):

| Date (PST) | Lane | What we saw | What it was |
|---|---|---|---|
| Nov 24 | A | loop not running | two loops after a double launch → T-035 single-loop lock |
| Nov 26 1:55 AM | B | no claim since setup | never started |
| Nov 26 5 AM → 9:30 AM | A, B | silent overnight | real stop, cause never recorded |
| Nov 26 (3×) | A, B | 45-min idle alerts | mid-task gaps (false alarms) |
| Nov 28 8:40 PM | A, B | ~1.5 h silent | long iteration (false alarm) |
| Nov 28 9:40 PM | B | 65 min, human asked to look | 4-phase sweep (false alarm) |
| Nov 29 5–7 AM | B | human asked to check | long sim diagnosis (false alarm) |
| Nov 29 7:32 AM | A | reported stopped | 5-h usage limit 8:08–8:40, then a long iteration (false alarm) |
| Nov 30 12:48 AM | B | silent since relaunch | clone broken by OneDrive (real) |
| Dec 1 8:20 AM → 4:15 PM | C | no push after a claim | real stall (window hung / stopped), uncommitted WIP; claim lapsed, B took over |
| Dec 1–2 | all | silent | usage limits / out of credits (real, not a fault) |
| Dec 2 10 PM → Dec 3 1:30 AM | C | claim "looked lapsed" | two 60 × set × 4 sweeps, ~2.5 h; A duplicated the task (wasted work) |
| Dec 3 11:39 PM → Dec 4 evening | all | A 3.5 h, then all ~12–19 h | real failure: clones in OneDrive (`cannot stat 'src'`) → T-190 watchdog built |
| Dec 5 3:44 → 7:20 AM | B | claim lapse, human checked the window | long sweep; commits made before a restart pushed only after it (false alarm) |
| Dec 5 9:35 AM | B | silent since 7:53 | human: "coder b is fine don't ask about it" (standing rule since) |
| Dec 5 9:12 PM | A | gap | a post-rebase check_all took 33 min (false alarm) |
| Dec 6 9:06 → 11:23 PM | C | silent, human notified | came back on its own; cause not recorded |
| Dec 7 4:58 → 8:47 AM | C | silent, human notified 8:16 | working; A-232 committed 06:18, **unpushed** until 08:47 (false alarm) |

**Count:** about 12 false alarms against 5 real stops, and **no real stop had its cause recorded remotely**. The false alarms
cost the human's attention and, twice, duplicated work. The real stops were found late (12–19 h on Dec 4).

**Typical step durations (audit):** check_all p50 167 s (A) / 229 s (B) / 558 s (C), max 1311 / 1504 / 2166 s; a phase-standard
60 × set arm ~12 min locally, a 4-phase sweep ~1 h, double sweeps ~2.5 h; CI ~17 min a run; error iterations ~0 min.

---

## 2. Principles (with the practice behind each)

### 2.1 Alive, progressing and ready are three different questions
- Kubernetes splits **startup** (slow starts get their own budget), **liveness** (restart me) and **readiness** (don't send me
  work). It warns that a bad liveness probe causes cascading restarts. [k8s probes]
- **A heartbeat from a separate thread lies:** it proves the process exists while the main work is deadlocked. Beat only
  after a real unit of work. [OneUptime deadlocks; watchdog-bounce pattern; "Why your AI agent health check is lying"]
- systemd's watchdog vocabulary is a good model for an agent: `STATUS=` (one-line status), `EXTEND_TIMEOUT_USEC=` ("this step is
  long, give me more time"), `WATCHDOG=trigger` ("I know I'm broken"), `ERRNO=` (why). [sd_notify]
- **For us:** our T-190 heartbeat is written by the PowerShell loop's own 5-s poll. It proves the loop is alive, not that claude
  or its child process is moving. It must not drive stall decisions.

### 2.2 Progress comes from the work, with a short inner timeout and a long outer budget
- **Temporal:** a long activity heartbeats often (10–30 s) with *details* (progress payload); the heartbeat timeout is 2–3× the
  interval; separately, Start-To-Close bounds the whole attempt. A long step that keeps heartbeating is never flagged. The
  activity's description exposes `last_heartbeat_time`, details, `attempt`, `last_failure`. [Temporal docs]
- **Prefect:** zombie if no event within 3× the heartbeat interval; **Airflow:** task heartbeat timeout. **Celery:** `PROGRESS`
  state with `{current, total}`; soft and hard time limits. [Prefect, Airflow, Celery docs]
- **Budgets from history:** Jenkins' elastic timeout (a percentage of past durations), Spark speculation (slow = 1.5 × the
  median, judged only after 75 % of peers finish), Dead Man's Snitch "Smart Alerts" learn the expected time. [Jenkins, Spark, DMS]
- **For us:** a fixed step-type vocabulary; every step has a start time, an expected duration (declared or learned), progress
  `{done, total}` where measurable (specs, sweep cases), and an ETA. Soft budget = max(declared, 1.5 × p95); hard = max(2 ×
  declared, 3 × p95).

### 2.3 Dead-man switches: start / success / fail, and grace sized to the job
- healthchecks.io: `/start` then success within the grace time, else down; explicit `/fail`; run ids pair overlapping runs.
  Cronitor: run / complete / fail events, **duration assertions** (too long *and* suspiciously short), `failure_tolerance`.
  Prometheus: a batch job's "not succeeded recently" threshold ≥ 2 full runs. [healthchecks, Cronitor, Prometheus]
- **For us:** today's rule ("no commit for N") is a period-only dead-man switch on a job whose length varies 1–4 h, the exact
  configuration these tools warn against. Each iteration and each long step becomes a run with start / success / fail.

### 2.4 Detect stalls with several signals, and confirm before alarming
- CI "no output" timeouts: CircleCI 10 min (`no_output_timeout`, warns about buffered output), Bitrise, Travis, Jenkins "No
  Activity". [CircleCI, Bitrise, Jenkins]
- **CPU:** a compute step that used almost no CPU for 10 min is waiting or deadlocked (Windows `Process.TotalProcessorTime`).
  GUI hang: `Process.Responding` (Studio has a window). [.NET docs]
- **Confirmation and hysteresis:** Nagios soft → hard after `max_check_attempts`; Kubernetes `failureThreshold`; Prometheus
  `for:` and `keep_firing_for`; flap detection; the SRE workbook's long + short windows. Phi-accrual detectors learn the normal
  gap distribution. [Nagios, Prometheus, SRE workbook, Pekko]
- **For us:** `last_progress_at` = the latest of: a hook or stream event, a `tool_progress` heartbeat with growing elapsed time
  *and* child CPU advancing, child output growing, worktree writes, a sweep / spec tick, a commit. STALLED only when all are
  stale for the step type's limit **on two consecutive checks**; low CPU means nothing during a model turn or a CI wait.

### 2.5 Alert on symptoms a human must act on; everything else is a digest or a log line
- Google SRE: pages must be "urgent, important, actionable, and real"; page on symptoms, put causes inside the page or on a
  dashboard; "when pages occur too frequently, employees … ignore incoming alerts"; "alerts that are less than 50 % accurate are
  broken" (Ewaschuk); every alert gets a playbook line (≈3× faster recovery). De-duplicate (PagerDuty `dedup_key`), group and
  inhibit (Alertmanager), pause after a surge (Cronitor). [SRE book ch. 6, Ewaschuk, SRE workbook on-call, Alertmanager]
- **For us:** this is the "boy who cried wolf" fix. Phone push only for DEAD, confirmed STALLED, BLOCKED on the human, HOST_DOWN
  > 30 min, or a red main nobody is fixing. Usage limits show their reset time and don't page. Track each alert's outcome.

### 2.6 The harness writes the status; the model writes the narrative
- Claude Code hooks fire deterministically: "certain actions always happen rather than relying on the LLM to choose". [hooks guide]
- Agents mis-report: MAST taxonomy (premature termination 6.2 %, unaware of termination 12.4 %, missing / incorrect
  verification 8–9 %); Anthropic's harness post (features marked done without end-to-end tests); "context anxiety" (wrapping up
  early). [MAST, Anthropic engineering]
- **For us:** Tier A (machine: wrapper + hooks + watchdog) answers *alive / where / how long / why stopped*. Tier B (model:
  STATUS, claims, a `lane step` declaration) answers *what it intends and why*. The Architect reads Tier A first.

---

## 3. What Claude Code gives us (official docs, code.claude.com)

Check the installed version first (`claude --version` on the PC); several items below are version-gated.

### 3.1 `claude -p --output-format stream-json --verbose` (headless; agent-sdk docs)
Newline-delimited JSON, one message per line, each with `type` / `subtype`, `uuid`, `session_id`:
- `system/init`: model, tools, `mcp_servers[{name, status}]`, `mcp_server_errors`, `claude_code_version`, `permissionMode`.
- `assistant` with a `tool_use` block (`id`, `name`, `input`): **the tool call starting now**; `user` with the `tool_result`.
- **`tool_progress`** (`tool_use_id`, `tool_name`, `elapsed_time_seconds`, `heartbeat: true`): "While a tool call runs in the main
  conversation, Claude Code emits a tool_progress message every 30 seconds with heartbeat: true … so you can distinguish a
  long-running call from a stalled session." Not emitted for tool calls inside a subagent. *Documented for the SDK stream; very
  likely in the CLI stream too: verify with a `sleep 90` run (T-240 part 0).*
- `system/api_retry` (`attempt`, `max_retries`, `retry_delay_ms`, `error_status`, `error` ∈ rate_limit / overloaded /
  server_error / authentication_failed / billing_error / …).
- `rate_limit_event` (`rate_limit_info{status: allowed | allowed_warning | rejected, resetsAt, utilization}`): **a usage limit with
  its reset time.**
- `system/status` (`compacting`), `system/compact_boundary` (`pre_tokens`), `system/permission_denied`.
- `system/session_state_changed` (`running` | `idle` | `requires_action`), only with `CLAUDE_CODE_EMIT_SESSION_STATE_EVENTS=1`.
- `system/task_started | task_progress | task_notification`: background Bash, Monitor, subagents.
- `result`: `subtype` (success, error_max_turns, error_during_execution, error_max_budget_usd, …), `is_error`, `duration_ms`,
  `num_turns`, `total_cost_usd`, `stop_reason`, **`terminal_reason`** (completed, max_turns, api_error, aborted_tools,
  prompt_too_long, model_error, budget_exhausted, …), `permission_denials[]`, `errors[]`, `api_error_status`, `session_id`.
- SIGTERM → exit 143 with no result for the open turn. A crash → `error_during_execution`, `stop_reason: null`. No `result`
  line and the process gone = died.
- `--session-id <uuid>` lets the wrapper name the session (and so the transcript file) up front.

### 3.2 Hooks (run in `-p`; not under `--bare`)
- Events: `SessionStart` (source startup / resume / compact …), `SessionEnd` (reason), `PreToolUse`, `PostToolUse`
  (`duration_ms`), `PostToolUseFailure` (`error`, `is_interrupt`, `duration_ms`), `PermissionRequest`, `PermissionDenied`,
  `Notification` (`notification_type`), `Stop` (`background_tasks[]`), **`StopFailure`** (`error` ∈ rate_limit,
  authentication_failed, billing_error, server_error, max_output_tokens, …), `PreCompact` / `PostCompact`, `SubagentStart` /
  `SubagentStop`, `TaskCreated` / `TaskCompleted`, and more.
- Every hook gets `session_id`, `prompt_id`, `transcript_path` (written asynchronously, may lag), `cwd`, `hook_event_name`;
  PreToolUse adds `tool_name`, `tool_input` (Bash: `command`, `description`, `timeout`, `run_in_background`), `tool_use_id`.
- Types: `command` (full user permissions: can write a file), `http` (POSTs the JSON), `mcp_tool`, `prompt`, `agent`.
  `"async": true` runs a command hook in the background (killed at `-p` teardown). Sync hooks block Claude: a heartbeat hook
  must be fast. Windows: `"shell": "powershell"`, `$env:CLAUDE_PROJECT_DIR`. `--debug-file` logs each hook run.
- **Limit:** nothing fires *during* one long tool call; "PreToolUse at T, no PostToolUse yet" = that tool has run since T.
- **Ours today:** only two heavy PreToolUse hooks (commit guard, coord lint), no heartbeat.

### 3.3 Timeouts that shape long steps (env-vars, tools-reference, mcp docs)
- `BASH_DEFAULT_TIMEOUT_MS` 120000 (2 min), `BASH_MAX_TIMEOUT_MS` 600000 (10 min). **At its timeout a foreground command is moved
  to the background, not killed** ("Command did not complete within its 120s timeout and was moved to the background").
- Background commands in unattended sessions: 30 min default, 2 h max; **in a `-p` run whose prompt is text: 10 min**, then
  "Background command … was stopped after reaching its background time limit". `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1` stops
  instead of moving. After the last turn `-p` waits up to `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS` (600000) for background work.
  (Changelog 2.1.321: "fixed `claude -p` telling Claude that background commands get 30 minutes when they are stopped after 10".)
- MCP: `MCP_TIMEOUT` (startup, 30 s); **`MCP_TOOL_TIMEOUT` default 100000000 ms ≈ 28 h**; `CLAUDE_CODE_MCP_TOOL_IDLE_TIMEOUT`
  aborts a call with no response or progress after 5 min (network) / 30 min (stdio). A hung Studio MCP call can sit 30 min.
- API: `CLAUDE_CODE_MAX_RETRIES` (10); stream idle watchdogs (first byte 180 s, event 300 s); `CLAUDE_CODE_RETRY_WATCHDOG=1`
  retries 429/529 indefinitely (looks like a hang unless the stream's `api_retry` events are watched).

### 3.4 OpenTelemetry (monitoring-usage docs)
`CLAUDE_CODE_ENABLE_TELEMETRY=1` + OTLP exporters. Events: `tool_result` (`tool_name`, `success`, `duration_ms`, `error_type`),
`api_request`, `api_error` (only after retries are exhausted), `api_retries_exhausted`, `compaction`, `mcp_server_connection`,
`tool_decision`; beta traces include `claude_code.tool.blocked_on_user`. Logs export every 5 s. There is **no periodic
liveness event**, and it reports only when something completes. Good for history later; not the first fix (needs a collector).

### 3.5 Transcripts and other
- `~/.claude/projects/<project>/<session-id>.jsonl`, saved continuously (asynchronously); format internal and unstable: use its
  mtime as a backup activity signal, never its schema.
- Task list tools (`TaskCreate` / `TaskUpdate`) are off by default on newer models; `CLAUDE_CODE_ENABLE_TODO_TOOLS=1` turns them on,
  and their `tool_use` inputs then show the current plan step in the stream.
- Permission prompts in `-p` don't hang by default (a call that needs approval is denied, `permission_denied` event), unless a
  permission host is configured. `--permission-mode auto` (ours) approves.
- Status line: terminal UI only.

---

## 4. What other agent systems do

- **OpenHands:** an explicit agent-state enum (RUNNING, AWAITING_USER_INPUT, PAUSED, STOPPED, FINISHED, ERROR, RATE_LIMITED,
  AWAITING_USER_CONFIRMATION …): rate limits and waiting-on-a-human are states, not errors. Its **StuckDetector** (on by
  default) flags: the same action → same observation 4×; the same action → error 3×; 3 identical messages; A/B ping-pong over 6
  steps; 10 condensations in a row. Comparisons drop noise (a shell observation compares only command + exit code).
- **SWE-agent:** a trajectory file per run and explicit `exit_status` (submitted, exit_cost, exit_context, exit_format, …); on
  any error path it **autosubmits the current diff**, so partial work is never silent.
- **GitHub Copilot coding agent:** a 👀 reaction within seconds, a draft PR with a "Copilot started work" event, the PR body
  updated with regular status messages, live session logs linked from every commit, "Copilot finished work" at the end;
  sessions time out after one hour.
- **Devin:** `status` events (working / blocked / finished) with `userActionRequired` and a message; `plan` events with per-entry
  status.
- **Cursor cloud agents (cautionary):** users read a frozen `updatedAt` on a lifecycle field (`ACTIVE`) as "hung"; the execution
  state lived elsewhere and the runs had finished. **Keep lifecycle and execution state separate; never infer "hung" from one
  stale timestamp.**
- **Aider:** progress is git: an auto-commit per edit, attributed "(aider)".
- **Anthropic engineering:** the long-running harness post (progress file + JSON feature list + one feature per session + a
  commit per session; JSON resists accidental edits better than Markdown); the multi-agent research post ("adding full
  production tracing let us diagnose why agents failed"; resume from checkpoints); the `/goal` docs ("with the default text
  output … a goal that runs many turns can look stuck. Add `--output-format stream-json --verbose`").
- **Research on failing trajectories:** repetition is several times higher in failures; failed runs are 12–83 % longer and more
  variable (Bouzenia & Pradel 2025; Majgaonkar et al. 2025). Long and repetitive is a warning sign; long alone is not.

---

## 5. Our tooling today (audit, file:line in the audit; summary)

| Piece | What it does | Visible remotely? |
|---|---|---|
| `tools/coder-loop.ps1` | one `claude -p --permission-mode auto --max-turns 250 --output-format json` per iteration in a `Start-Job`; LOOP_RESULT routing; error backoff 120 → 900 s; idle steps 2 → 15 min | no (loop logs git-ignored) |
| T-190 heartbeat `.cache/heartbeat-<lane>` | state start / run / sleep / exit, `claudeStart`, `jobPid`, `failSig` / `failRun`; refreshed every ≤ 30 s **by the loop's poll** | no |
| T-190 watchdog | restart a dead / stale (> 20 min) loop (≤ 3 an hour); **kill any claude call > 60 min**; alert on 5 identical failures or the restart cap (usage / rate limit never alert) → toast + HUMAN.md commit only if the clone is clean, on main, nothing unpushed, claude not running | only that HUMAN.md line, which has **never** been pushed |
| T-125 `logs/iterations-<lane>.jsonl` | duration, turns, tokens, cost, subtype, is_error, loop_result, heads | no (no session_id, error signature, task id) |
| T-174 idle gate | wakes an idle lane on coord changes / red main | no |
| `.claude/settings.json` hooks | PreToolUse commit guard + coord lint | n/a (no heartbeat) |
| Coder prompt / PROTOCOL | claim → one commit at the end → LOOP_RESULT; "no bookkeeping-only commits", "no follow-up commits"; claims lapse after 90 min without a commit | claims and end commits only |

**Gaps (from the audit):** commits are the only remote signal; the protocol discourages intermediate commits; local commits
wait for the end of an iteration to be pushed; the 90-min claim lapse uses commits as liveness (caused duplicate work twice);
usage limits look like death; the heartbeat can't see a hung child; the 60-min kill hits long legitimate iterations and is
logged only locally; the watchdog's remote alert path almost never qualifies; a clean exit (Ctrl+C, MaxIter) leaves no trace;
the watchdog itself has no remote liveness and starts only from the launchers; `--output-format json` gives no live progress;
no hook records anything; the "don't ask about B" rule means a real B stall is unreported by design (a published status fixes
that without asking).

---

## 6. Design: Lane Status v1

### 6.1 Components
1. **Stream wrapper (coder-loop.ps1).** Run `claude -p … --output-format stream-json --verbose --session-id <uuid>` with
   `CLAUDE_CODE_EMIT_SESSION_STATE_EVENTS=1`; tee every line to `logs/stream-<lane>-<iter>.jsonl`; keep a parsed live state in
   `.cache/lane-<lane>.json`: `last_event_at`, current tool (`name`, short input such as the Bash command, `started_at`, last
   `tool_progress.elapsed_time_seconds`), `api_retry` (attempt, error), `rate_limit` (status, `resetsAt`), compactions, and at
   the end the `result` (`subtype`, `terminal_reason`, `num_turns`, cost, `permission_denials`) plus `LOOP_RESULT`. LOOP_RESULT is
   still read from the `result` text, so loop routing is unchanged.
2. **Hook heartbeat (belt and braces).** One fast `command` hook (`"shell": "powershell"`) on `PreToolUse`, `PostToolUse`,
   `PostToolUseFailure`, `StopFailure`, `Notification`, `PreCompact`, `SessionEnd` that appends one line
   (`ts, event, session_id, tool_name, tool_use_id, short input, duration_ms, error`) to `.cache/lane-events-<lane>.jsonl`.
   Separate from the two heavy PreToolUse hooks; must add < 50 ms per call (measure).
3. **Step declarations (cooperative, cheap).** `lune run tools/lane step start <type> --expect <dur> [--total N]`,
   `step progress <n>`, `step end ok|fail`, `blocked <kind> "<ref>"`. `tools/check_all` and `tools/sim_sweep` call the progress
   tick themselves (per spec batch / per case), so the model doesn't have to remember; the coder prompt asks for `step start`
   before any step expected to take > 10 min (sweeps, full suites, Studio sessions).
4. **Watchdog as the publisher and judge.** Every 60 s per lane: read the heartbeat, the live state, the hook events, the step
   file, child-process CPU (`TotalProcessorTime` deltas of the claude tree), Studio `Responding`, and git (last local commit,
   unpushed count). Compute the state (6.2), write `status/<lane>.json` and `status/host.json`, and **push to the orphan branch
   `status`** from a separate worktree (append-only commits, never force; on every state transition, else every 10 min while
   running). Add `status` to `ci.yml`'s `branches-ignore` first (CI runs on every branch today). The watchdog replaces the
   unconditional 60-min kill with the stall rule below and keeps a flight recorder (last 200 events + last 100 output lines of the
   active child), pushing a short post-mortem to `status/postmortem/<lane>-<iter>.json` on DEAD / STALLED / LOOPING.
5. **Supervisor (Architect check-ins).** `git fetch origin status` and read the JSON each check-in; treat stale files as UNKNOWN
   (never as their last value); page the human only per 6.4. A host file stale > 15 min = HOST_DOWN (PC asleep / off / watchdog
   dead), which suppresses lane alerts.

### 6.2 States (one per lane; reason code never empty)
| State | Decided by | Shown as |
|---|---|---|
| **WORKING** | an event / heartbeat / child-CPU / output / file / tick within the step type's no-progress limit, elapsed ≤ soft budget | `C WORKING · check_all 212/340 · 6m (p50 9m) · tool Bash since 14:02` |
| **SLOW** | elapsed > soft budget, progress still arriving | digest line |
| **STALLED** | every progress signal stale for the step's limit on **2 consecutive checks**, or elapsed > hard budget with no progress in the last limit | page, with the post-mortem |
| **LOOPING** | the same failing (tool, normalised input, error) 3× in a step, or the same check_all failure signature in 3 iterations | digest (page if > 2 h) |
| **BLOCKED(kind)** | `rate_limit_event rejected` (→ `usage_limit until resetsAt`), `api_retry` in progress (→ `api_retry n/10`), Studio not connected, CI pending, a human question, a lock | shows the reason and the until-time; page only for kind = human > 30 min |
| **IDLE** | LOOP_RESULT IDLE; `next_wake_at` from the idle step | info; page only if a wake is missed by > 2 × the step |
| **BACKOFF** | an error iteration; `failSig`, `failRun`, `next_retry_at` | info; the existing 5-identical-failures alert becomes a page |
| **STOPPED** | LOOP_RESULT STOP, `coord/STOP`, MaxIter, a lane move, Ctrl+C (exit without a clean result) | info (Ctrl+C / unknown exit → page once) |
| **DEAD** | loop process gone without a clean stop, confirmed on 2 checks | page, with exit code and last events |
| **UNKNOWN / HOST_DOWN** | status file stale (> 2 × interval + 5 min) / host file stale > 15 min | page HOST_DOWN only if > 30 min and not a planned off time |

Extra fields every status carries: `unpushed_commits` and `last_local_commit_at` (today's C case), `claim` (task id from
CLAIMS), `iteration` (id, started_at, session_id), `step` (type, started_at, expected_s, progress, eta), `last_error`,
`published_at`, `seq` (monotonic; a reset = the watchdog restarted).

### 6.3 Step types and starting limits (replaced by learned p95 after 5 samples per type)
| Step type | No-progress limit | Soft budget | Hard budget |
|---|---|---|---|
| `llm_turn` (model thinking, no tool running) | 20 min with no stream event and no transcript growth | — | 60 min with no tool call |
| `check_all` (affected) | 10 min with no output **and** tree CPU < 1 % | 1.5 × p95 (start 15 min) | 3 × p95 (start 40 min) |
| `check_all_full` | same | start 45 min | start 90 min |
| `sim_sweep` | 3 × the case tick interval (start 15 min) | 1.5 × the ETA from ticks | 3 × the ETA |
| `studio` (MCP calls) | 5 min with no MCP return, or Studio `Responding` false on 3 checks | 1.5 × p95 | 3 × p95 |
| `ci_wait`, human, lock, usage limit | never STALLED: BLOCKED with its own until-time | — | 2 × expected, then a digest line |

**Bash / MCP timeouts to set in the loop** (so a long test isn't silently backgrounded or cut, and a hung Studio call can't sit
28 h): `BASH_DEFAULT_TIMEOUT_MS` and `BASH_MAX_TIMEOUT_MS` ≥ the longest step (e.g. 4 h), `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS`
raised to match, `MCP_TOOL_TIMEOUT` ≈ 15 min (Studio calls are short; a hung one should fail fast and show up as a
`PostToolUseFailure`). Values confirmed on the PC in part 0 before they're set.

### 6.4 Who gets told what
- **The human's phone (push, via the Architect's check-ins):** DEAD; STALLED (confirmed, with the post-mortem's one-line cause);
  BLOCKED on him > 30 min; HOST_DOWN > 30 min; BACKOFF with the same alertable failure 5×; red main > 30 min with nobody on it.
  One message per `lane:state:iteration`; a recovery line when it clears; reminders at most every 3 h.
- **Never pushed:** WORKING, SLOW, IDLE (empty queue), usage-limit BLOCKED (shown with its reset time in the status line), a long
  sweep. The Architect's one-line check-in status names each lane's state instead of "silent since".
- **Digest (once a day, in HUMAN.md / the check-in):** SLOW, LOOPING, IDLE with work queued, steps whose p95 drifted > 50 %,
  and each alert's outcome (real / false). A rule under 50 % precision is re-tuned; new rules run digest-only for a week.
- **The B rule stays:** the Architect never asks the human about B; B's published state is reported only if it is DEAD / STALLED.

### 6.5 Protocol changes (coder side)
- Push local commits **at once** (a commit that sits unpushed for hours is invisible work; today's C case).
- Before a step expected > 10 min: `lune run tools/lane step start <type> --expect <dur>` (a 1-second local call, no commit).
- The 90-min claim lapse reads the published state: a claim lapses only if its lane is DEAD / STOPPED / STALLED or IDLE on
  another task, never for a WORKING lane with no commit.
- Iteration records (`iterations-*.jsonl`) gain `session_id`, `terminal_reason`, the claim id and the failure signature.

---

## 7. Rollout (T-240)
- **Part 0 (PC facts, ~30 min, lane C; any lane if C is busy):** `claude --version`; a `-p` stream-json run of `sleep 90` →
  is `tool_progress` in the CLI stream?; current values of the Bash / MCP / background env vars on the PC; grep the last week's
  transcripts / loop logs for "moved to the background" and "stopped after reaching its background time limit" (did our long
  check_all / sweeps get cut?); the hook shell on Windows. Report in STATUS-C; no code.
- **Part 1 (pure, C):** `tests/LaneState.luau`: the stream-json + hook-event parser, the state machine (6.2), step budgets and
  learned p95 (6.3), stall / loop rules, staleness and the status JSON schema; table rows for every state and transition,
  ±1 check around each threshold, mutants.
- **Part 2 (loop + hooks, C):** coder-loop.ps1 / .sh → stream-json + tee + session id + the env timeouts; the fast hook in
  `.claude/settings.json`; iter_log fields. Dry-run rows (`-FakeClaude`) for a long tool, a hung child, an API retry, a usage
  limit and a crash.
- **Part 3 (publisher, C):** the watchdog computes the state and pushes the `status` branch (CI ignore first), host file, flight
  recorder; the unconditional 60-min kill is replaced by STALLED + hard budget. Coming online needs the loops and the watchdog
  restarted once on the PC: a HUMAN.md line when ready.
- **Part 4 (cooperative signals, C, with B for sweeps):** `tools/lane step`, progress ticks in check_all and sim_sweep, the
  coder-prompt / PROTOCOL lines (6.5).
- **Architect side (me, when part 3 is live):** check-ins read the `status` branch; the status line names each lane's state; the
  page rules of 6.4 replace "no commit for N".

---

## 8. Not verified / open
- `tool_progress` and `session_state_changed` in plain CLI stream-json (documented for the SDK; part 0 checks).
- Whether `-p` exits or waits at a usage limit without the retry watchdog (undocumented); part 0 should find one in the loop logs.
- Hook shell default on Windows (set `"shell": "powershell"` explicitly).
- The transcript format (internal; use mtime only).
- Pushing ~150 small commits a day to a `status` branch is within GitHub's norms but adds clutter; a separate small status repo
  or a gist is the alternative if the human prefers (his call: third-party push services such as ntfy are also his call).

---

## Sources
**Claude Code (official):** https://code.claude.com/docs/en/headless · https://code.claude.com/docs/en/hooks ·
https://code.claude.com/docs/en/hooks-guide · https://code.claude.com/docs/en/cli-reference ·
https://code.claude.com/docs/en/agent-sdk/agent-loop · https://code.claude.com/docs/en/agent-sdk/typescript ·
https://code.claude.com/docs/en/agent-sdk/python · https://code.claude.com/docs/en/agent-sdk/todo-tracking ·
https://code.claude.com/docs/en/monitoring-usage · https://code.claude.com/docs/en/env-vars ·
https://code.claude.com/docs/en/tools-reference · https://code.claude.com/docs/en/mcp ·
https://code.claude.com/docs/en/sessions · https://code.claude.com/docs/en/errors ·
https://code.claude.com/docs/en/network-config · https://code.claude.com/docs/en/goal ·
https://code.claude.com/docs/en/statusline · https://raw.githubusercontent.com/anthropics/claude-code/v2.1.321/CHANGELOG.md ·
https://github.com/anthropics/claude-code/issues/54434 · https://github.com/anthropics/claude-code/issues/28482

**Anthropic engineering:** https://anthropic.com/engineering/effective-harnesses-for-long-running-agents ·
https://anthropic.com/engineering/effective-context-engineering-for-ai-agents ·
https://www.anthropic.com/engineering/multi-agent-research-system · https://anthropic.com/engineering/harness-design-long-running-apps

**Monitoring practice:** https://www.kubernetes.io/docs/concepts/configuration/liveness-readiness-startup-probes/ ·
https://man7.org/linux/man-pages/man3/sd_watchdog_enabled.3.html · https://manpages.debian.org/trixie/libsystemd-dev/sd_notify.3.en.html ·
https://oneuptime.com/blog/post/2026-02-09-liveness-probes-detect-deadlocks/view ·
https://sysdesign-wiki.pages.dev/patterns/watchdog-bounce-on-deadlock/ ·
https://dev.to/clevagent/why-your-ai-agent-health-check-is-lying-to-you-2ib1 ·
https://healthchecks.sre.cfainstitute.org/docs/configuring_checks/ (healthchecks.io docs mirror) ·
https://cronitor.io/docs/cron-job-monitoring · https://api.deadmanssnitch.com/blog/smart-alerts-and-error-notices ·
https://prometheus.io/docs/practices/alerting/ · https://docs.temporal.io/encyclopedia/detecting-activity-failures ·
https://docs.temporal.io/design-patterns/long-running-activity · https://airflow.apache.org/docs/apache-airflow/stable/troubleshooting.html ·
https://www.prefect.io/docs/v3/advanced/detect-zombie-flows · https://docs.celeryq.dev/en/v5.6.3/_sources/userguide/tasks.rst.txt ·
https://plugins.jenkins.io/build-timeout/ · https://learn.microsoft.com/en-us/azure/hdinsight/spark/what-is-speculative-execution-in-spark ·
https://support.circleci.com/hc/en-us/articles/360045268074 · https://docs.bitrise.io/en/bitrise-ci/workflows-and-pipelines/steps/detecting-and-aborting-hanging-steps ·
https://learn.microsoft.com/en-us/dotnet/api/system.diagnostics.process.responding ·
https://pekko.apache.org/docs/pekko/1.0/typed/failure-detector.html ·
https://assets.nagios.com/downloads/nagioscore/docs/nagioscore/4/en/statetypes.html ·
https://prometheus.io/docs/prometheus/3.9/configuration/alerting_rules/ · https://sre.google/sre-book/monitoring-distributed-systems/ ·
https://sre.google/workbook/alerting-on-slos/ · https://sre.google/workbook/on-call/ ·
https://docs.google.com/document/d/199PqyG3UsyXlwieHaqbGiWVa8eMWi8zzAn0YfcApr8Q/mobilebasic (Ewaschuk) ·
https://docs.pagerduty.com/incident-management/incidents/event-management · https://prometheus.io/docs/alerting/alertmanager/ ·
https://upptime.js.org/docs · https://kubernetes.io/docs/reference/kubernetes-api/definitions/condition-v1-meta/ ·
https://opentelemetry.io/docs/specs/otel/logs/data-model/ · https://charity.wtf/2022/08/15/live-your-best-life-with-structured-events ·
https://www.kernel.org/doc/html/v6.13/trace/debugging.html

**Agent systems:** https://docs.openhands.dev/sdk/guides/agent-stuck-detector ·
https://huggingface.co/spaces/Backup-bdg/OpenHands/raw/main/openhands/controller/stuck.py ·
https://learn.microsoft.com/en-us/training/modules/github-copilot-code-agent/3-assign-track-troubleshoot-copilot-code-agent-tasks ·
https://docs.github.com/en/copilot/how-tos/use-copilot-agents/coding-agent/track-copilot-sessions ·
https://docs.devin.ai/sdk/guides/watching-sessions.md · https://forum.cursor.com/t/cloud-agents-freeze-mid-run-and-never-reach-a-terminal-state-60-consecutive-account-wide-since-18-aug/168957 ·
https://aider.chat/docs/git.html · https://docs.langchain.com/langsmith/alerts.md · https://langfuse.com/changelog/2025-11-05-langfuse-for-agents.md ·
https://raw.githubusercontent.com/open-telemetry/semantic-conventions-genai/main/docs/gen-ai/gen-ai-agent-spans.md ·
https://arxiv.org/html/2506.18824v2 · https://arxiv.org/html/2511.00197v1 · https://arxiv.org/html/2503.13657v3 (MAST)
