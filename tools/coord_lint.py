#!/usr/bin/env python3
"""T-176 (plan G1): coord ID and STATE guard, run where the Architect commits.

Python 3 standard library only. Rules (TASKS.md T-176):
  1. STATE (coord/architect/STATE.md) keeps the header keys `Last reviewed commit`, `Next task ID`, `Next review ID`,
     `Next answer ID`, `Next run-request ID`, and no Next-ID counter goes down against the old side (HEAD).
     Checked only when STATE changed, so an old STATE never blocks an unrelated commit.
  2. Each new `### X-###` heading (X in T R A Q X) is unused in that kind's files anywhere in coord/** (archives
     included), and for T / R / A / X it is below its counter in the new STATE. "New" = the kind's heading count for
     that ID went up. A verbatim archive move keeps the count, so it passes.
  3. No size rule.

Exit codes: 0 = pass, 1 = block (the output then has a line starting `coord_lint: BLOCK`). Any crash prints a
`coord_lint: WARN` line and exits 0 (fail open; CI is the backstop). An Architect-owned coord/architect/LINT_BYPASS with
a one-line reason skips the check and logs the skip.

Modes:
  --staged             old = HEAD, new = the index (git pre-commit hook, tools/githooks/pre-commit)
  --worktree           old = HEAD, new = the working tree (tracked + untracked coord files)
  --range OLD NEW      each first-parent commit in OLD..NEW against its parent (CI, coord-lint.yml)
  --claude-hook        reads Claude Code's PreToolUse JSON on stdin: `git commit` -> --worktree, `git push` ->
                       merge-base(HEAD, upstream)..HEAD; anything else passes at once
  --repo PATH          the repository (default: the current directory)
  --strict             a crash exits 2 instead of passing (CI only, so the backstop itself can't go quietly green)
Tests: python3 tools/test_coord_lint.py (rows a-e of T-176 + mutation rows).
"""

import json
import os
import re
import subprocess
import sys

STATE_PATH = "coord/architect/STATE.md"
BYPASS_PATH = "coord/architect/LINT_BYPASS"
BYPASS_LOG = ".cache/coord_lint/bypass.log"

# Basename prefix -> the heading kind that file defines (archives share the prefix: TASKS-done, REVIEWS-closed ...).
KIND_FILES = (
    ("RUN_REQUESTS", "X"),
    ("TASKS", "T"),
    ("REVIEWS", "R"),
    ("ANSWERS", "A"),
    ("QUESTIONS", "Q"),
)

# STATE header key -> the kind of its counter (None = a plain value).
STATE_KEYS = (
    ("Last reviewed commit", None),
    ("Next task ID", "T"),
    ("Next review ID", "R"),
    ("Next answer ID", "A"),
    ("Next run-request ID", "X"),
)

HEADING_RE = re.compile(r"^### ([TRAQX])-(\d+)\b", re.MULTILINE)
GIT_CMD_RE = re.compile(r"\bgit\s+(?:-\S+\s+(?:[^\s-]\S*\s+)?)*(commit|push)\b")


class Block(Exception):
    pass


# ---------------------------------------------------------------------------------------------------------------
# Pure part (tests call these directly)


def kind_of(path):
    """The heading kind a coord file defines, or None (STATUS, CLAIMS, RUN_RESULTS ... define nothing)."""
    if not path.startswith("coord/") or not path.endswith(".md"):
        return None
    base = path.rsplit("/", 1)[-1]
    for prefix, kind in KIND_FILES:
        if base == prefix + ".md" or base.startswith(prefix + "-"):
            return kind
    return None


def heading_counts(files):
    """{(kind, number): count} over every defining file; a file counts only headings of its own kind."""
    counts = {}
    for path, text in files.items():
        kind = kind_of(path)
        if kind is None:
            continue
        for m in HEADING_RE.finditer(text):
            if m.group(1) != kind:
                continue
            key = (kind, int(m.group(2)))
            counts[key] = counts.get(key, 0) + 1
    return counts


def parse_state(text):
    """(values, missing): values maps each header key to its text (counters -> int); missing lists absent keys.
    Only the header (before the first `## ` line) counts, so a note quoting a key further down doesn't."""
    header = re.split(r"^## ", text, maxsplit=1, flags=re.MULTILINE)[0]
    values = {}
    missing = []
    for key, kind in STATE_KEYS:
        m = re.search(r"^\s*-?\s*\*\*" + re.escape(key) + r":\*\*\s*(\S.*)$", header, re.MULTILINE)
        if not m:
            missing.append(key)
            continue
        value = m.group(1).strip()
        if kind is None:
            values[key] = value
            continue
        c = re.match(kind + r"-(\d+)\b", value)
        if not c:
            missing.append(key)
            continue
        values[key] = int(c.group(1))
    return values, missing


def counter_for(values, kind):
    for key, k in STATE_KEYS:
        if k == kind:
            return values.get(key)
    return None


def lint(old, new):
    """old / new: {path: text} of coord files. Returns the list of block reasons (empty = pass)."""
    reasons = []
    old_state = old.get(STATE_PATH)
    new_state = new.get(STATE_PATH)
    new_values = None
    if new_state is None:
        if old_state is not None:
            reasons.append(f"{STATE_PATH} was deleted")
    else:
        new_values, missing = parse_state(new_state)
        if new_state != old_state:
            if missing:
                reasons.append(f"{STATE_PATH} header is missing {', '.join(missing)}")
            if old_state is not None:
                old_values, _ = parse_state(old_state)
                for key, kind in STATE_KEYS:
                    if kind is None or key not in old_values or key not in new_values:
                        continue
                    if new_values[key] < old_values[key]:
                        reasons.append(
                            f"{STATE_PATH} {key} went down: {kind}-{old_values[key]:03d} -> {kind}-{new_values[key]:03d}"
                        )

    old_counts = heading_counts(old)
    new_counts = heading_counts(new)
    for key in sorted(new_counts):
        kind, num = key
        before = old_counts.get(key, 0)
        after = new_counts[key]
        if after <= before:
            continue
        ident = f"{kind}-{num:03d}"
        if before > 0 or after > 1:
            reasons.append(f"### {ident} is already used ({after} headings, was {before}); take the next free ID")
        if new_values is not None:
            counter = counter_for(new_values, kind)  # None for Q: QUESTIONS has no STATE counter
            if counter is not None and num >= counter:
                reasons.append(f"### {ident} is not below its counter {kind}-{counter:03d}; bump STATE's counter")
    return reasons


def is_git_command(command):
    """'commit' / 'push' when a shell command line runs `git commit` / `git push`, else None."""
    m = GIT_CMD_RE.search(command or "")
    return m.group(1) if m else None


def bypass_reason(text):
    """The reason in a LINT_BYPASS file, or None when the file has no reason (then it doesn't bypass)."""
    for line in (text or "").splitlines():
        if line.strip():
            return line.strip()
    return None


# ---------------------------------------------------------------------------------------------------------------
# IO part


def git(repo, *args, stdin=None):
    r = subprocess.run(
        ["git", "-C", repo, *args],
        input=stdin,
        capture_output=True,
        timeout=60,
    )
    if r.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)} failed: {r.stderr.decode('utf-8', 'replace').strip()}")
    return r.stdout


def wanted(path):
    return path == STATE_PATH or path == BYPASS_PATH or kind_of(path) is not None


def read_blobs(repo, entries):
    """entries: [(path, blob sha)] -> {path: text} via one `git cat-file --batch`."""
    if not entries:
        return {}
    out = git(repo, "cat-file", "--batch", stdin="".join(f"{sha}\n" for _, sha in entries).encode())
    files = {}
    pos = 0
    for path, _ in entries:
        nl = out.index(b"\n", pos)
        header = out[pos:nl].decode().split()
        if len(header) < 3 or header[1] == "missing":
            raise RuntimeError(f"cat-file: no blob for {path}")
        size = int(header[2])
        start = nl + 1
        files[path] = out[start : start + size].decode("utf-8", "replace")
        pos = start + size + 1
    return files


def read_commit(repo, ref):
    entries = []
    for line in git(repo, "ls-tree", "-r", ref, "--", "coord").decode("utf-8", "replace").splitlines():
        meta, path = line.split("\t", 1)
        parts = meta.split()
        if parts[1] == "blob" and wanted(path):
            entries.append((path, parts[2]))
    return read_blobs(repo, entries)


def read_index(repo):
    entries = []
    for line in git(repo, "ls-files", "-s", "--", "coord").decode("utf-8", "replace").splitlines():
        meta, path = line.split("\t", 1)
        if wanted(path):
            entries.append((path, meta.split()[1]))
    return read_blobs(repo, entries)


def read_worktree(repo):
    files = {}
    listed = git(repo, "ls-files", "-co", "--exclude-standard", "--", "coord").decode("utf-8", "replace")
    for path in sorted(set(listed.splitlines())):
        full = os.path.join(repo, path)
        if wanted(path) and os.path.isfile(full):
            with open(full, "rb") as f:
                files[path] = f.read().decode("utf-8", "replace")
    return files


def has_head(repo):
    return subprocess.run(["git", "-C", repo, "rev-parse", "--verify", "-q", "HEAD"], capture_output=True).returncode == 0


def log_bypass(repo, where, reason):
    print(f"coord_lint: SKIP ({where}: LINT_BYPASS: {reason})", file=sys.stderr)
    try:
        path = os.path.join(repo, BYPASS_LOG)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a", encoding="utf-8") as f:
            f.write(f"{where}\t{reason}\n")
    except OSError:
        pass


def check_pair(repo, where, old, new):
    """Returns True when the pair passes (or is bypassed)."""
    if BYPASS_PATH in new:
        reason = bypass_reason(new[BYPASS_PATH])
        if reason is not None:
            log_bypass(repo, where, reason)
            return True
        print(f"coord_lint: WARN {BYPASS_PATH} has no reason line, so it does not bypass", file=sys.stderr)
    reasons = lint(old, new)
    for r in reasons:
        print(f"coord_lint: BLOCK ({where}) {r}", file=sys.stderr)
    return not reasons


def run(argv):
    repo = "."
    args = list(argv)
    if "--repo" in args:
        i = args.index("--repo")
        repo = args[i + 1]
        del args[i : i + 2]
    if not args:
        raise RuntimeError("no mode given (--staged / --worktree / --range OLD NEW / --claude-hook)")
    mode = args[0]

    if mode == "--claude-hook":
        payload = json.loads(sys.stdin.read() or "{}")
        command = ((payload or {}).get("tool_input") or {}).get("command") or ""
        what = is_git_command(command)
        if what is None:
            return 0
        if what == "commit":
            mode = "--worktree"
        else:
            upstream = None
            for ref in ("@{upstream}", "origin/main"):
                try:
                    upstream = git(repo, "rev-parse", "--verify", "-q", ref).decode().strip()
                    break
                except RuntimeError:
                    continue
            if not upstream:
                print("coord_lint: WARN no upstream to compare the push with; skipped", file=sys.stderr)
                return 0
            base = git(repo, "merge-base", "HEAD", upstream).decode().strip()
            mode, args = "--range", ["--range", base, "HEAD"]

    if mode in ("--staged", "--worktree"):
        if not has_head(repo):
            return 0
        old = read_commit(repo, "HEAD")
        new = read_index(repo) if mode == "--staged" else read_worktree(repo)
        return 0 if check_pair(repo, mode.lstrip("-"), old, new) else 1

    if mode == "--range":
        old_ref, new_ref = args[1], args[2]
        commits = git(repo, "rev-list", "--reverse", "--first-parent", f"{old_ref}..{new_ref}").decode().split()
        ok = True
        for sha in commits:
            touched = git(repo, "diff-tree", "--no-commit-id", "--name-only", "-r", "-m", "--first-parent", sha, "--", "coord")
            if not touched.strip():
                continue
            parent = git(repo, "rev-parse", f"{sha}^").decode().strip()
            if not check_pair(repo, sha[:8], read_commit(repo, parent), read_commit(repo, sha)):
                ok = False
        return 0 if ok else 1

    raise RuntimeError(f"unknown mode {mode}")


def main(argv):
    strict = "--strict" in argv
    argv = [a for a in argv if a != "--strict"]
    try:
        return run(argv)
    except Exception as e:  # noqa: BLE001 - fail open on any crash (T-176: CI is the backstop)
        if strict:
            print(f"coord_lint: ERROR the lint crashed (--strict): {type(e).__name__}: {e}", file=sys.stderr)
            return 2
        print(f"coord_lint: WARN the lint crashed, so it passes: {type(e).__name__}: {e}", file=sys.stderr)
        return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
