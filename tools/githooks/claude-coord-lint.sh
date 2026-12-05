#!/bin/sh
# T-176: Claude Code PreToolUse hook (.claude/settings.json). Only `git commit` / `git push` command lines reach the
# lint; a block exits 2 (Claude Code refuses the tool call), everything else exits 0.
input=$(cat)
case "$input" in
*git*commit* | *git*push*) ;;
*) exit 0 ;;
esac
printf '%s' "$input" | sh "$(dirname "$0")/run-coord-lint.sh" --claude-hook || exit 2
exit 0
