#!/bin/sh
# T-176: runs tools/coord_lint.py with the given mode and fails OPEN: exit 1 only on a lint verdict (exit 1 plus a
# `coord_lint: BLOCK` line). No python, a missing lint, a crash or a timeout print a WARN and exit 0 (CI is the backstop).
# Env (tests): COORD_LINT_PYTHONS = the interpreters to try (default "python3 python"), COORD_LINT_TIMEOUT = seconds (60).
root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "coord_lint: WARN not in a git repo; skipped" >&2; exit 0; }
lint="$root/tools/coord_lint.py"
if [ ! -f "$lint" ]; then
	echo "coord_lint: WARN tools/coord_lint.py is missing; skipped" >&2
	exit 0
fi
py=""
for c in ${COORD_LINT_PYTHONS:-python3 python}; do
	# The version probe skips the Windows Store "python3" stub, which exists but doesn't run.
	if command -v "$c" >/dev/null 2>&1 && "$c" -c "import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)" >/dev/null 2>&1; then
		py=$c
		break
	fi
done
if [ -z "$py" ]; then
	echo "coord_lint: WARN no python3 found, so the coord lint is skipped (CI coord-lint.yml still runs it)" >&2
	exit 0
fi
limit=${COORD_LINT_TIMEOUT:-60}
if command -v timeout >/dev/null 2>&1; then
	out=$(timeout "$limit" "$py" "$lint" --repo "$root" "$@" 2>&1)
else
	out=$("$py" "$lint" --repo "$root" "$@" 2>&1)
fi
rc=$?
[ -n "$out" ] && printf '%s\n' "$out" >&2
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q '^coord_lint: BLOCK'; then
	echo "coord_lint: blocked. Fix the IDs / STATE, or (Architect only) put a one-line reason in coord/architect/LINT_BYPASS." >&2
	exit 1
fi
if [ "$rc" -ne 0 ]; then
	echo "coord_lint: WARN the lint exited $rc without a verdict (crash or timeout), so it passes" >&2
fi
exit 0
