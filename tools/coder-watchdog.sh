#!/usr/bin/env bash
# T-190: coder-loop watchdog wrapper (macOS / Linux / Git Bash). The logic is tools/coder_watchdog.luau +
# tests/Watchdog.luau; see tools/coder-watchdog.ps1 for what it does.
#   ./tools/coder-watchdog.sh              run in this terminal (Ctrl+C to stop)
#   ./tools/coder-watchdog.sh --detach     start in the background (nohup, log in logs/coder-watchdog.log), return
#   ./tools/coder-watchdog.sh once --dry   one tick that only prints what it would do
set -u
cd "$(dirname "$0")/.."
if [ "${1:-}" = "--detach" ]; then
  shift
  mkdir -p logs
  nohup lune run tools/coder_watchdog run "$@" > /dev/null 2>&1 &
  echo "Started the coder watchdog (PID $!)."
  exit 0
fi
if [ "${1:-}" = "once" ]; then shift; exec lune run tools/coder_watchdog once "$@"; fi
exec lune run tools/coder_watchdog run "$@"
