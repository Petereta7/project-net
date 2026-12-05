#!/usr/bin/env bash
# Runs Claude Code (the Coder) in a loop: one unit of work per iteration, fresh context each time.
# macOS / Linux / Git Bash on Windows.   Usage:  ./tools/coder-loop.sh
# Stop it any time with Ctrl+C, or by creating the file coord/STOP (also stops the Architect).
set -u
cd "$(dirname "$0")/.."

WORK_SLEEP=${WORK_SLEEP:-20}      # seconds to wait after an iteration that did work
IDLE_STEPS=(120 240 480 900)      # T-174: wait after the 1st / 2nd / 3rd / 4th+ IDLE in a row (tests/IdleGate STEPS)
ERROR_MIN=${ERROR_MIN:-120}       # error / usage-limit backoff: 120 -> 240 -> 480 -> 900 max, reset by WORKED / IDLE
ERROR_MAX=${ERROR_MAX:-900}
POLL_EVERY=${POLL_EVERY:-20}      # during an idle wait: run the idle gate this often (tests/IdleGate PollEvery)
MAX_ITER=${MAX_ITER:-500}
LOG=coord/coder/loop.log
LANE=${LANE:-A}                    # T-125: names logs/iterations-<lane>.jsonl
LOCK=coord/coder/loop.lock  # gitignored; holds the PID of the running loop

# One Coder loop only: two loops would work on the same task and fight over commits.
if [ -f "$LOCK" ]; then
  lock_pid=$(tr -dc '0-9' < "$LOCK")
  if [ -n "$lock_pid" ] && [ "$lock_pid" != "$$" ] && kill -0 "$lock_pid" 2>/dev/null; then
    echo "Another Coder loop is already running (PID $lock_pid) - not starting a second one."
    exit 0
  fi
fi
echo $$ > "$LOCK"

# T-190: heartbeat for tools/coder-watchdog.sh (format in tests/Watchdog.luau): beat <state> [key=value ...]
BEAT=.cache/heartbeat-$LANE
fail_sig=""; fail_run=0
beat() {
  local state=$1; shift
  mkdir -p .cache 2>/dev/null
  { echo "lane=$LANE"; echo "pid=$$"; echo "dir=$(pwd)"; echo "time=$(date +%s)"; echo "state=$state"
    for kv in "$@"; do echo "$kv"; done
    if [ -n "$fail_sig" ]; then echo "failSig=$fail_sig"; echo "failRun=$fail_run"; fi
  } > "$BEAT" 2>/dev/null
}
trap 'beat exit; rm -f "$LOCK"' EXIT
beat start

log() { echo "$1" | tee -a "$LOG"; }
# T-174 part 2 (U1): tools/idle_gate (tests/IdleGate). mark = this iteration's last-seen origin/main; poll = wake on a
# watched coord file change or a red main head (0 tokens). A STATE-only commit never wakes the lane.
gate() { lune run tools/idle_gate "$1" "$LANE" 2>/dev/null | tr -d '\r'; }
# wait_loop <why> <seconds> [gate]: sleeps; returns early on coord/STOP or (with gate) when the idle gate says wake
# (sets woken=1).
wait_loop() {
  woken=0
  log "-> wait $2 s ($1)"
  local end=$((SECONDS + $2)) next=$((SECONDS + POLL_EVERY)) wake=$(($(date +%s) + $2)) tick=0
  beat sleep "until=$wake"
  while [ "$SECONDS" -lt "$end" ]; do
    tick=$((tick + 1)); [ $((tick % 30)) -eq 0 ] && beat sleep "until=$wake"
    [ -f coord/STOP ] && return
    if [ -n "${3:-}" ] && [ "$SECONDS" -ge "$next" ]; then
      next=$((SECONDS + POLL_EVERY))
      local answer; answer=$(gate poll)
      case "$answer" in wake\ *) log "-> $answer - skipping the rest of the wait"; woken=1; return ;; esac
    fi
    sleep 1
  done
}

error_streak=0
idle_streak=0
for ((i = 1; i <= MAX_ITER; i++)); do
  if [ -f coord/STOP ]; then echo "coord/STOP found - exiting."; exit 0; fi
  log "=== iteration $i  $(date) ==="
  iter_start=$(date +%s)
  marked=$(gate mark); case "$marked" in marked\ *) ;; *) log "-> idle gate: $marked" ;; esac

  head_before=$(git rev-parse --short HEAD 2>/dev/null)
  # T-190: claude in the background so the heartbeat keeps ticking (the watchdog kills a call stuck over 60 min)
  raw_file=$(mktemp)
  claude -p "$(cat tools/coder-prompt.md)" --permission-mode auto --max-turns 250 --output-format json > "$raw_file" 2>&1 &
  cpid=$!; claude_start=$(date +%s); n=0
  beat run "claudeStart=$claude_start" "jobPid=$cpid"
  while kill -0 "$cpid" 2>/dev/null; do
    sleep 5; n=$((n + 1)); [ $((n % 6)) -eq 0 ] && beat run "claudeStart=$claude_start" "jobPid=$cpid"
  done
  wait "$cpid" 2>/dev/null
  raw=$(cat "$raw_file"); rm -f "$raw_file"
  # T-125: one line of logs/iterations-$LANE.jsonl; scan claude's .result (raw output if the tool fails).
  tmp=$(mktemp); printf '%s' "$raw" > "$tmp"
  out=$(lune run tools/iter_log record "$LANE" "$tmp" "$iter_start" "$(date +%s)" "$head_before"     "$(git rev-parse --short HEAD 2>/dev/null)" 2>/dev/null)
  rm -f "$tmp"; [ -n "$out" ] || out=$raw
  printf '%s\n' "$out" >> "$LOG"
  result=$(printf '%s\n' "$out" | grep -o 'LOOP_RESULT: [A-Z]*' | tail -1)
  echo "-> ${result:-no LOOP_RESULT (error or usage limit?)}"

  if [ -z "$result" ] && printf '%s' "$out" | grep -qiE "max[ _]turns"; then
    echo "-> hit the turn limit; continuing the same task next iteration"; error_streak=0; idle_streak=0; fail_sig=""; fail_run=0; wait_loop "turn limit" "$WORK_SLEEP"; continue
  fi
  case "$result" in
    *STOP*)   exit 0 ;;
    *WORKED*) error_streak=0; idle_streak=0; fail_sig=""; fail_run=0; wait_loop worked "$WORK_SLEEP" ;;
    *IDLE*)   error_streak=0; fail_sig=""; fail_run=0; idle_streak=$((idle_streak + 1))
              k=$((idle_streak < ${#IDLE_STEPS[@]} ? idle_streak : ${#IDLE_STEPS[@]}))
              wait_loop "idle #$idle_streak" "${IDLE_STEPS[$((k - 1))]}" gate
              [ "$woken" = 1 ] && idle_streak=0 ;;
    *)        idle_streak=0; tail -5 "$LOG"
              tmp=$(mktemp); printf '%s' "$out" > "$tmp"
              sig=$(lune run tools/coder_watchdog sig "$tmp" 2>/dev/null | tr -d '\r\n=' ); rm -f "$tmp"
              [ -n "$sig" ] || sig="unknown (signature tool failed)"
              if [ "$sig" = "$fail_sig" ]; then fail_run=$((fail_run + 1)); else fail_sig=$sig; fail_run=1; fi
              w=$((ERROR_MIN << (error_streak < 3 ? error_streak : 3))); [ "$w" -gt "$ERROR_MAX" ] && w=$ERROR_MAX
              error_streak=$((error_streak + 1)); wait_loop "error #$error_streak, backoff" "$w" ;;
  esac
done
