#!/usr/bin/env bash
# Runs Claude Code (the Coder) in a loop: one unit of work per iteration, fresh context each time.
# macOS / Linux / Git Bash on Windows.   Usage:  ./tools/coder-loop.sh
# Stop it any time with Ctrl+C, or by creating the file coord/STOP (also stops the Architect).
set -u
cd "$(dirname "$0")/.."

WORK_SLEEP=${WORK_SLEEP:-20}      # seconds to wait after an iteration that did work
IDLE_SLEEP=${IDLE_SLEEP:-600}     # seconds to wait when nothing to do (waiting for Architect review)
ERROR_SLEEP=${ERROR_SLEEP:-1800}  # seconds to wait after an error / usage limit
MAX_ITER=${MAX_ITER:-500}
LOG=coord/coder/loop.log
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
trap 'rm -f "$LOCK"' EXIT

for ((i = 1; i <= MAX_ITER; i++)); do
  if [ -f coord/STOP ]; then echo "coord/STOP found - exiting."; exit 0; fi
  echo "=== iteration $i  $(date) ===" | tee -a "$LOG"

  out=$(claude -p "$(cat tools/coder-prompt.md)" --permission-mode auto --max-turns 250 2>&1)
  printf '%s\n' "$out" >> "$LOG"
  result=$(printf '%s\n' "$out" | grep -o 'LOOP_RESULT: [A-Z]*' | tail -1)
  echo "-> ${result:-no LOOP_RESULT (error or usage limit?)}"

  if [ -z "$result" ] && printf '%s' "$out" | grep -qi "max turns"; then
    echo "-> hit the turn limit; continuing the same task next iteration"; sleep "$WORK_SLEEP"; continue
  fi
  case "$result" in
    *STOP*)   exit 0 ;;
    *WORKED*) sleep "$WORK_SLEEP" ;;
    *IDLE*)   sleep "$IDLE_SLEEP" ;;
    *)        tail -5 "$LOG"; sleep "$ERROR_SLEEP" ;;
  esac
done
