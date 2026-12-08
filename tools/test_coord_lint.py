#!/usr/bin/env python3
"""T-176 rows (+ R-196 hook-command rows) for tools/coord_lint.py and tools/githooks (python3 stdlib + git + sh; no lune).

Run: python3 tools/test_coord_lint.py [-v]
Rows (a)-(e) are TASKS T-176's; the rest pin each rule and the fail-open paths. MUTANTS re-runs a row against a mutated
copy of the lint and expects that row to fail, so each rule has a row that notices when it is switched off.
Real-history rows (bead08d blocked, c173138 passes, 3a08d2e blocked) run when those commits are in this clone.
"""

import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True  # importlib loads of the lint must not leave tools/__pycache__ behind

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
LINT = os.path.join(HERE, "coord_lint.py")
HOOKS = os.path.join(HERE, "githooks")


def load(src_path, name="coord_lint_under_test"):
    spec = importlib.util.spec_from_file_location(name, src_path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def state(t=10, r=10, a=10, x=5, notes="- note one\n- note two\n"):
    return (
        "# Architect state (memory between scheduled runs)\n\n"
        "- **Last reviewed commit:** abc1234 (test)\n"
        f"- **Next task ID:** T-{t:03d}\n"
        f"- **Next review ID:** R-{r:03d}\n"
        f"- **Next answer ID:** A-{a:03d}\n"
        f"- **Next run-request ID:** X-{x:03d}\n\n"
        "## Notes to future self\n" + notes
    )


BASE = {
    "coord/architect/STATE.md": state(),
    "coord/architect/TASKS.md": "# Task queue\n\n---\n\n### T-008 — eight\nbody\n\n### T-009 — nine\nbody\n",
    "coord/architect/REVIEWS.md": "# Reviews\n\n### R-008 — minor — eight\nbody\n",
    "coord/architect/ANSWERS.md": "# Answers\n\n### A-009 (Q-003)\nbody\n",
    "coord/architect/RUN_REQUESTS.md": "# Run requests\n\n### X-004 — four\n",
    "coord/architect/archive/TASKS-done.md": "# Done\n\n### T-001 — one\nbody\n",
    "coord/coder/QUESTIONS.md": "# Questions\n\n### Q-003 — three\n",
    "coord/coder/STATUS-C.md": "# Status\n\n### T-008 — DONE @ abc (Coder C)\n",
}


def check(cond, msg):
    if not cond:
        raise AssertionError(msg)


class Ctx:
    """One temp repo holding BASE committed, with the lint under test (src) and the real hooks copied in."""

    def __init__(self, src=LINT, hooks=True):
        self.src = src
        self.mod = load(src)
        self.dir = tempfile.mkdtemp(prefix="coord_lint_")
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.email", "t@example.invalid")
        self.git("config", "user.name", "t")
        self.git("config", "core.autocrlf", "false")
        os.makedirs(os.path.join(self.dir, "tools", "githooks"))
        shutil.copy(src, os.path.join(self.dir, "tools", "coord_lint.py"))
        for f in os.listdir(HOOKS):
            shutil.copy(os.path.join(HOOKS, f), os.path.join(self.dir, "tools", "githooks", f))
        for path, text in BASE.items():
            self.write(path, text)
        self.git("add", "-A")
        self.git("commit", "-qm", "base")
        if hooks:
            self.git("config", "core.hooksPath", "tools/githooks")

    def close(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def git(self, *args, check_rc=True):
        r = subprocess.run(["git", "-C", self.dir, *args], capture_output=True, text=True)
        if check_rc and r.returncode != 0:
            raise RuntimeError(f"git {args}: {r.stderr}")
        return r

    def path(self, rel):
        return os.path.join(self.dir, *rel.split("/"))

    def write(self, rel, text):
        p = self.path(rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)

    def read(self, rel):
        with open(self.path(rel), encoding="utf-8") as f:
            return f.read()

    def append(self, rel, text):
        self.write(rel, self.read(rel) + text)

    def lint(self, *args, stdin=None):
        r = subprocess.run(
            [sys.executable, self.src, "--repo", self.dir, *args], capture_output=True, text=True, input=stdin
        )
        return r.returncode, r.stderr

    def staged(self):
        self.git("add", "-A")
        return self.lint("--staged")

    def sh(self, script, *args, env=None, stdin=None):
        e = dict(os.environ)
        e.update(env or {})
        r = subprocess.run(
            ["sh", os.path.join("tools", "githooks", script), *args],
            cwd=self.dir,
            capture_output=True,
            text=True,
            env=e,
            input=stdin,
        )
        return r.returncode, r.stderr


def blocked(rc_err):
    rc, err = rc_err
    return rc == 1 and "coord_lint: BLOCK" in err


def passed(rc_err):
    rc, err = rc_err
    return rc == 0 and "coord_lint: BLOCK" not in err


# ---------------------------------------------------------------------------------------------------------------
# Rows. Each takes a Ctx and raises AssertionError on failure (so MUTANTS can run them against a mutated lint).


def row_a_sequential_reuse(c):
    # The bead08d pattern: R-008 exists and STATE's counter is past it; a later commit adds a second ### R-008.
    c.append("coord/architect/REVIEWS.md", "\n### R-008 — minor — a different finding\n")
    check(blocked(c.staged()), "a second ### R-008 must block")
    c.git("reset", "-q", "--hard")
    c.write("coord/architect/REVIEWS.md", BASE["coord/architect/REVIEWS.md"] + "\n### R-009 — minor — new\n")
    check(passed(c.staged()), "a fresh R-009 below counter R-010 must pass")


def row_a_reuse_from_archive(c):
    # "Unused anywhere, archives included": T-001 lives only in archive/TASKS-done.md.
    c.append("coord/architect/TASKS.md", "\n### T-001 — reused\n")
    check(blocked(c.staged()), "reusing an archived T-001 must block")


def row_b_script_commit_blocked(c):
    # The pre-commit hook runs for a commit made inside a script, not only for Claude's own tool call.
    head = c.git("rev-parse", "HEAD").stdout.strip()
    c.append("coord/architect/REVIEWS.md", "\n### R-008 — dup\n")
    c.git("add", "-A")
    r = subprocess.run(["sh", "-c", "git commit -qm scripted"], cwd=c.dir, capture_output=True, text=True)
    check(r.returncode != 0, f"sh -c 'git commit' must be refused, got rc {r.returncode}")
    check("coord_lint: BLOCK" in r.stderr, "the refusal names the lint verdict")
    check(c.git("rev-parse", "HEAD").stdout.strip() == head, "HEAD must not move")
    c.git("reset", "-q", "--hard")
    c.append("coord/architect/REVIEWS.md", "\n### R-009 — new\n")
    c.git("add", "-A")
    r = subprocess.run(["sh", "-c", "git commit -qm scripted-ok"], cwd=c.dir, capture_output=True, text=True)
    check(r.returncode == 0, f"a clean scripted commit goes through: {r.stderr}")


def row_c_archive_shrink(c):
    # The c173138 pattern: finished items move verbatim to the archive, STATE's notes shrink, a counter goes up.
    tasks = c.read("coord/architect/TASKS.md")
    moved = "### T-008 — eight\nbody\n\n"
    c.write("coord/architect/TASKS.md", tasks.replace(moved, ""))
    c.append("coord/architect/archive/TASKS-done.md", "\n" + moved)
    c.write("coord/architect/STATE.md", state(t=11, notes=""))
    c.write("coord/architect/archive/STATE-notes-old.md", "- note one\n- note two\n")
    check(passed(c.staged()), "a verbatim archive move + a STATE shrink must pass")


def row_d_cp_tasks_state(c):
    c.write("coord/architect/STATE.md", c.read("coord/architect/TASKS.md"))
    rc_err = c.staged()
    check(blocked(rc_err), "cp TASKS.md STATE.md must block")
    check("header is missing" in rc_err[1], "the reason names the missing header keys")


def row_counter_down(c):
    c.write("coord/architect/STATE.md", state(r=9))
    rc_err = c.staged()
    check(blocked(rc_err) and "went down" in rc_err[1], "Next review ID R-010 -> R-009 must block")


def row_counter_up_passes(c):
    c.write("coord/architect/STATE.md", state(t=12, r=11, a=10, x=6))
    check(passed(c.staged()), "counters going up pass")


def row_missing_key(c):
    c.write("coord/architect/STATE.md", state().replace("- **Next answer ID:** A-010\n", ""))
    rc_err = c.staged()
    check(blocked(rc_err) and "Next answer ID" in rc_err[1], "a dropped header key must block")


def row_state_deleted(c):
    os.remove(c.path("coord/architect/STATE.md"))
    check(blocked(c.staged()), "deleting STATE must block")


def row_not_below_counter(c):
    # The e8a7737 pattern: A-010 added while STATE still says Next answer ID A-010.
    c.append("coord/architect/ANSWERS.md", "\n### A-010 (Q-004)\n")
    rc_err = c.staged()
    check(blocked(rc_err) and "not below its counter" in rc_err[1], "a new A-010 at counter A-010 must block")
    c.write("coord/architect/STATE.md", state(a=11))
    check(passed(c.staged()), "with the counter bumped to A-011 it passes")


def row_two_new_same_id(c):
    # Two fresh headings with one ID in one commit (count 0 -> 2).
    c.append("coord/architect/TASKS.md", "\n### T-009x\n")  # not a heading match (no word boundary) -> ignored
    c.append("coord/architect/RUN_REQUESTS.md", "\n### X-004 — again\n")
    check(blocked(c.staged()), "a second X-004 must block")
    c.git("reset", "-q", "--hard")
    c.write("coord/architect/STATE.md", state(r=12))
    c.append("coord/architect/REVIEWS.md", "\n### R-010 — a\n\n### R-010 — b\n")
    check(blocked(c.staged()), "two new R-010 headings in one commit must block")


def row_question_dup(c):
    c.append("coord/coder/QUESTIONS.md", "\n### Q-003 — again\n")
    check(blocked(c.staged()), "a second Q-003 must block")
    c.git("reset", "-q", "--hard")
    c.append("coord/coder/QUESTIONS.md", "\n### Q-500 — far ahead\n")
    check(passed(c.staged()), "Q has no STATE counter, so only uniqueness applies")


def row_status_headings_ignored(c):
    # STATUS / CLAIMS / RUN_RESULTS headings repeat IDs on purpose (DONE reports); they define nothing.
    c.append("coord/coder/STATUS-C.md", "\n### T-008 — DONE again @ def (Coder C)\n### R-008 — fixed\n")
    check(passed(c.staged()), "STATUS headings never block")


def row_cross_kind_ignored(c):
    # A file defines only its own kind: a ### Q-009 sub-heading quoted in ANSWERS is neither a Q nor a second A-009.
    c.append("coord/architect/ANSWERS.md", "\n### Q-009 (quoted)\n")
    check(passed(c.staged()), "a cross-kind heading never blocks")


def row_old_bad_state_no_block(c):
    # A STATE that is already broken at HEAD doesn't block a commit that leaves it alone.
    c.write("coord/architect/STATE.md", "# Architect state\n\nnothing\n")
    c.git("add", "-A")
    c.git("commit", "-qm", "broken state", "--no-verify")
    c.append("coord/coder/QUESTIONS.md", "\n### Q-004 — new\n")
    check(passed(c.staged()), "an untouched STATE is not re-linted")


def row_bypass(c):
    c.append("coord/architect/REVIEWS.md", "\n### R-008 — dup\n")
    c.write("coord/architect/LINT_BYPASS", "\n")
    rc_err = c.staged()
    check(blocked(rc_err), "a LINT_BYPASS without a reason does not bypass")
    c.write("coord/architect/LINT_BYPASS", "lint bug on archive renames, fixing in T-999\n")
    rc, err = c.staged()
    check(rc == 0 and "SKIP" in err and "fixing in T-999" in err, "a LINT_BYPASS with a reason skips and says why")
    with open(c.path(".cache/coord_lint/bypass.log"), encoding="utf-8") as f:
        check("fixing in T-999" in f.read(), "the skip is logged")


def row_e_no_python(c):
    c.append("coord/architect/REVIEWS.md", "\n### R-008 — dup\n")
    c.git("add", "-A")
    rc, err = c.sh("run-coord-lint.sh", "--staged", env={"COORD_LINT_PYTHONS": "no-such-python-xyz"})
    check(rc == 0, f"no python must let the commit through, got rc {rc}")
    check("WARN no python3 found" in err, "and print the documented warning")
    rc, err = c.sh("run-coord-lint.sh", "--staged", env={"COORD_LINT_PYTHONS": os.path.basename(sys.executable)})
    check(rc == 1 and "BLOCK" in err, f"with python the same stage blocks (control), got rc {rc}: {err}")


def row_e_crash_passes(c):
    # A crash in the lint warns and passes; a non-BLOCK exit 1 (an uncaught traceback) also passes.
    c.append("coord/architect/REVIEWS.md", "\n### R-008 — dup\n")
    c.git("add", "-A")
    py = {"COORD_LINT_PYTHONS": os.path.basename(sys.executable)}
    rc, err = c.lint("--range", "no-such-ref", "HEAD")
    check(rc == 0 and "WARN the lint crashed" in err, f"a caught crash passes with a WARN, got {rc}: {err}")
    rc, err = c.lint("--strict", "--range", "no-such-ref", "HEAD")
    check(rc == 2, "--strict turns a crash into exit 2 (CI)")
    c.write("tools/coord_lint.py", "raise RuntimeError('boom')\n")
    rc, err = c.sh("run-coord-lint.sh", "--staged", env=py)
    check(rc == 0 and "without a verdict" in err, f"a raw traceback (exit 1, no BLOCK line) passes, got {rc}")
    if shutil.which("timeout"):
        c.write("tools/coord_lint.py", "import time\ntime.sleep(20)\n")
        rc, err = c.sh("run-coord-lint.sh", "--staged", env=dict(py, COORD_LINT_TIMEOUT="1"))
        check(rc == 0 and "without a verdict" in err, f"a timeout passes with a WARN, got {rc}")
    os.remove(c.path("tools/coord_lint.py"))
    rc, err = c.sh("run-coord-lint.sh", "--staged", env=py)
    check(rc == 0 and "missing" in err, "a missing lint passes with a WARN")


def row_claude_hook(c):
    py = {"COORD_LINT_PYTHONS": os.path.basename(sys.executable)}
    c.append("coord/architect/REVIEWS.md", "\n### R-008 — dup\n")  # unstaged: the commit hook reads the worktree
    payload = json.dumps({"tool_input": {"command": 'git add -A && git commit -m "x"'}})
    rc, err = c.sh("claude-coord-lint.sh", env=py, stdin=payload)
    check(rc == 2 and "BLOCK" in err, f"a commit over a reused ID exits 2 for Claude Code, got {rc}: {err}")
    for cmd in ("git status", "lune run tools/check_all", "git log --grep commit", "echo push"):
        rc, err = c.sh("claude-coord-lint.sh", env=py, stdin=json.dumps({"tool_input": {"command": cmd}}))
        check(rc == 0, f"{cmd!r} is not a commit / push and passes, got {rc}")
    c.git("checkout", "--", ".")
    rc, err = c.sh("claude-coord-lint.sh", env=py, stdin=payload)
    check(rc == 0, f"a clean commit passes, got {rc}: {err}")


def row_claude_hook_push(c):
    # push compares merge-base(HEAD, upstream)..HEAD, commit by commit.
    origin = tempfile.mkdtemp(prefix="coord_lint_origin_")
    try:
        subprocess.run(["git", "init", "-q", "--bare", origin], check=True)
        c.git("remote", "add", "origin", origin)
        c.git("push", "-q", "-u", "origin", "main")
        c.append("coord/architect/REVIEWS.md", "\n### R-008 — dup\n")
        c.git("add", "-A")
        c.git("commit", "-qm", "dup", "--no-verify")
        py = {"COORD_LINT_PYTHONS": os.path.basename(sys.executable)}
        payload = json.dumps({"tool_input": {"command": "git push"}})
        rc, err = c.sh("claude-coord-lint.sh", env=py, stdin=payload)
        check(rc == 2 and "BLOCK" in err, f"pushing a commit with a reused ID is refused, got {rc}: {err}")
    finally:
        shutil.rmtree(origin, ignore_errors=True)


def row_pure_tables(c):
    m = c.mod
    for path, kind in (
        ("coord/architect/TASKS.md", "T"),
        ("coord/architect/archive/TASKS-done.md", "T"),
        ("coord/architect/archive/REVIEWS-closed.md", "R"),
        ("coord/architect/archive/ANSWERS-001-066.md", "A"),
        ("coord/coder/archive/QUESTIONS-answered.md", "Q"),
        ("coord/architect/RUN_REQUESTS.md", "X"),
        ("coord/coder/RUN_RESULTS.md", None),
        ("coord/coder/archive/RUN_RESULTS-X001-X010.md", None),
        ("coord/coder/STATUS-C.md", None),
        ("coord/coder/CLAIMS-C.md", None),
        ("docs/TASKS.md", None),
    ):
        check(m.kind_of(path) == kind, f"kind_of({path}) = {m.kind_of(path)}, want {kind}")
    for cmd, want in (
        ("git commit -m x", "commit"),
        ("git -C repo commit -qm x", "commit"),
        ("git -c a=b push", "push"),
        ("lune run tools/check_all && git add -A && git commit -m y", "commit"),
        ("git push origin main", "push"),
        ("git log --oneline", None),
        ("git show HEAD:coord/x", None),
        ("echo commit", None),
    ):
        check(m.is_git_command(cmd) == want, f"is_git_command({cmd!r}) = {m.is_git_command(cmd)}, want {want}")
    values, missing = m.parse_state(state() + "- **Next task ID:** T-001 (a note quoting the key)\n")
    check(missing == [] and values["Next task ID"] == 10, "the header value wins over a note further down")
    dropped = state().replace("- **Next task ID:** T-010\n", "") + "- **Next task ID:** T-010 (only in a note)\n"
    values, missing = m.parse_state(dropped)
    check(missing == ["Next task ID"], f"a key only in the notes counts as missing, got {missing}")
    values, missing = m.parse_state(state().replace("T-010", "R-010"))
    check(missing == ["Next task ID"], f"a counter of the wrong kind counts as missing, got {missing}")
    check(m.bypass_reason("\n  why  \n") == "why" and m.bypass_reason(" \n") is None, "bypass_reason")


ROWS = [
    row_a_sequential_reuse,
    row_a_reuse_from_archive,
    row_b_script_commit_blocked,
    row_c_archive_shrink,
    row_d_cp_tasks_state,
    row_counter_down,
    row_counter_up_passes,
    row_missing_key,
    row_state_deleted,
    row_not_below_counter,
    row_two_new_same_id,
    row_question_dup,
    row_status_headings_ignored,
    row_cross_kind_ignored,
    row_old_bad_state_no_block,
    row_bypass,
    row_e_no_python,
    row_e_crash_passes,
    row_claude_hook,
    row_claude_hook_push,
    row_pure_tables,
]

# (name, exact text in coord_lint.py, replacement, the row that must turn red)
MUTANTS = [
    ("reuse check off", "if before > 0 or after > 1:", "if False:", row_a_sequential_reuse),
    ("archives not counted", 'base.startswith(prefix + "-")', "False", row_a_reuse_from_archive),
    ("same-commit dup allowed", "if before > 0 or after > 1:", "if before > 0:", row_two_new_same_id),
    ("counter-down check off", "if new_values[key] < old_values[key]:", "if False:", row_counter_down),
    ("counter must not move", "if new_values[key] < old_values[key]:", "if new_values[key] != old_values[key]:", row_counter_up_passes),
    ("header keys not checked", "            if missing:\n", "            if False:\n", row_d_cp_tasks_state),
    ("deleted STATE allowed", "        if old_state is not None:\n            reasons.append", "        if False:\n            reasons.append", row_state_deleted),
    ("below-counter off", "if counter is not None and num >= counter:", "if False:", row_not_below_counter),
    ("STATUS defines IDs", 'if not path.startswith("coord/") or not path.endswith(".md"):\n        return None', 'if not path.startswith("coord/") or not path.endswith(".md"):\n        return None\n    if "STATUS" in path:\n        return "T"', row_status_headings_ignored),
    ("old STATE always linted", "        if new_state != old_state:\n", "        if True:\n", row_old_bad_state_no_block),
    ("empty bypass honoured", "        if reason is not None:\n            log_bypass", "        if True:\n            log_bypass", row_bypass),
    ("crash blocks", "        return 0\n\n\nif __name__", "        return 1\n\n\nif __name__", row_e_crash_passes),
    ("STATUS headings: kind not matched", "            if m.group(1) != kind:\n                continue\n", "", row_cross_kind_ignored),
    ("header = whole file", 're.split(r"^## ", text, maxsplit=1, flags=re.MULTILINE)[0]', "text", row_pure_tables),
    ("counter kind not checked", r'c = re.match(kind + r"-(\d+)\b", value)', r'c = re.match(r"[A-Z]-(\d+)\b", value)', row_pure_tables),
    ("push not linted", 'if what == "commit":', 'if what == "commit" or True:', row_claude_hook_push),
]


class Rows(unittest.TestCase):
    pass


def make_row_test(row):
    def test(self):
        c = Ctx()
        try:
            row(c)
        finally:
            c.close()

    return test


for _row in ROWS:
    setattr(Rows, "test_" + _row.__name__, make_row_test(_row))


class Mutants(unittest.TestCase):
    def test_every_mutant_is_killed(self):
        with open(LINT, encoding="utf-8") as f:
            source = f.read()
        survivors = []
        for name, old, new, row in MUTANTS:
            self.assertEqual(source.count(old), 1, f"mutant {name!r}: anchor must occur exactly once")
            tmp = tempfile.mkdtemp(prefix="coord_lint_mut_")
            try:
                src = os.path.join(tmp, "coord_lint.py")
                with open(src, "w", encoding="utf-8", newline="\n") as f:
                    f.write(source.replace(old, new))
                c = Ctx(src=src)
                try:
                    row(c)
                    survivors.append(name)
                except AssertionError:
                    pass
                finally:
                    c.close()
            finally:
                shutil.rmtree(tmp, ignore_errors=True)
        self.assertEqual(survivors, [], f"mutants not killed: {survivors}")


class RealHistory(unittest.TestCase):
    """The commits the plan names (skipped when this clone doesn't have them)."""

    def lint_commit(self, sha):
        if subprocess.run(["git", "-C", ROOT, "cat-file", "-e", sha + "^{commit}"], capture_output=True).returncode:
            self.skipTest(f"{sha} not in this clone")
        r = subprocess.run(
            [sys.executable, LINT, "--repo", ROOT, "--strict", "--range", sha + "^", sha], capture_output=True, text=True
        )
        return r.returncode, r.stderr

    def test_bead08d_r190_reuse_blocked(self):
        rc, err = self.lint_commit("bead08da")
        self.assertEqual(rc, 1, err)
        self.assertIn("### R-190 is already used", err)

    def test_c173138_archive_shrink_passes(self):
        rc, err = self.lint_commit("c1731381")
        self.assertEqual(rc, 0, err)

    def test_3a08d2e_state_overwrite_blocked(self):
        rc, err = self.lint_commit("3a08d2ea")
        self.assertEqual(rc, 1, err)
        self.assertIn("header is missing", err)


# ---------------------------------------------------------------------------------------------------------------
# R-196: the .claude PreToolUse hook commands must not depend on the session's cwd. A session that `cd`s into a
# subfolder had every Bash call refused (`sh: cannot open tools/githooks/claude-coord-lint.sh`, exit 2 = block).
# The commands find the project as $CLAUDE_PROJECT_DIR, else `git rev-parse --show-toplevel`, cd there, and fail
# OPEN (WARN, exit 0) when the script is missing. These rows read the real .claude/settings.json and run its commands
# with `sh -c` from a subfolder of a scratch repo; HOOK_MUTANTS edit the commands and expect a row to fail.

SETTINGS = os.path.join(ROOT, ".claude", "settings.json")
NOT_COMMIT = json.dumps({"tool_input": {"command": "git status"}})
BAD_COMMIT = json.dumps({"tool_input": {"command": 'git add -A && git commit -m "x"'}})
FAKE_LUNE = (
    "#!/bin/sh\n"
    'if [ -f tools/hook_commit_guard.luau ]; then echo "fake-lune at root: $*" >&2; else echo "fake-lune not at root" >&2; fi\n'
)
# R-234: a POSIX stand-in for the sourced tools/githooks/lane-event.sh (the real one is bash; CI's sh is dash).
FAKE_LANE_EVENT = (
    'if [ -f tools/hook_commit_guard.luau ]; then echo "lane-event at root: $NET_LANE" >&2; '
    'else echo "lane-event not at root" >&2; fi\n'
)
LANE_ENV = {"NET_LANE": "Z"}
# The pre-R-234 lane-event command (c567a26): cwd-relative when CLAUDE_PROJECT_DIR is unset.
PRE_R234_LANE = '[ -n "${NET_LANE:-}" ] || exit 0; . "${CLAUDE_PROJECT_DIR:-.}/tools/githooks/lane-event.sh"'


def hook_commands(path=SETTINGS):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    # R-234: every event's hooks (the lane-event hook is on seven events), not only PreToolUse
    return [
        h["command"]
        for entries in data["hooks"].values()
        for entry in entries
        for h in entry["hooks"]
        if h.get("type") == "command"
    ]


def run_hook(cmd, cwd, stdin, env):
    r = subprocess.run(["sh", "-c", cmd], cwd=cwd, capture_output=True, text=True, env=env, input=stdin)
    return r.returncode, r.stderr


def row_hooks_anchored(cmds, static=True):
    guard = [c for c in cmds if "hook_commit_guard" in c]
    lint = [c for c in cmds if "claude-coord-lint.sh" in c]
    lane = list(dict.fromkeys(c for c in cmds if "lane-event.sh" in c))
    check(len(guard) == 1 and len(lint) == 1, f"settings.json has the commit guard and the coord lint hooks: {cmds}")
    for cmd in cmds if static else ():
        check("${CLAUDE_PROJECT_DIR" in cmd, f"hook command is anchored to $CLAUDE_PROJECT_DIR: {cmd}")
        check("git rev-parse --show-toplevel" in cmd, f"hook command falls back to the git top level: {cmd}")
    c = Ctx(hooks=False)
    bin_dir = tempfile.mkdtemp(prefix="coord_lint_bin_")
    outside = tempfile.mkdtemp(prefix="coord_lint_outside_")
    try:
        with open(os.path.join(bin_dir, "lune"), "w", encoding="utf-8", newline="\n") as f:
            f.write(FAKE_LUNE)
        os.chmod(os.path.join(bin_dir, "lune"), 0o755)
        c.write("tools/hook_commit_guard.luau", "-- stand-in; fake lune only checks that it exists\n")
        c.write("tools/githooks/lane-event.sh", FAKE_LANE_EVENT)
        sub = c.path("coord/coder")
        base = dict(os.environ)
        base.pop("CLAUDE_PROJECT_DIR", None)
        base.pop("NET_LANE", None)  # R-234: a lane loop sets it; the rows set it themselves
        base["PATH"] = bin_dir + os.pathsep + base.get("PATH", "")
        base["COORD_LINT_PYTHONS"] = os.path.basename(sys.executable)
        variants = (
            ("no CLAUDE_PROJECT_DIR, cwd = subfolder", sub, base),
            ("CLAUDE_PROJECT_DIR set, cwd = subfolder", sub, dict(base, CLAUDE_PROJECT_DIR=c.dir)),
            ("CLAUDE_PROJECT_DIR set, cwd outside the repo", outside, dict(base, CLAUDE_PROJECT_DIR=c.dir)),
        )
        for name, cwd, env in variants:
            rc, err = run_hook(guard[0], cwd, NOT_COMMIT, env)
            check(rc == 0 and "fake-lune at root: run tools/hook_commit_guard" in err, f"{name}: guard runs at the root, got {rc}: {err}")
            rc, err = run_hook(lint[0], cwd, NOT_COMMIT, env)
            check(rc == 0, f"{name}: a non-commit command passes the coord lint hook, got {rc}: {err}")
            for cmd in lane:
                # R-234: with NET_LANE the lane-event script runs at the root; without it the hook does nothing
                rc, err = run_hook(cmd, cwd, NOT_COMMIT, dict(env, **LANE_ENV))
                check(rc == 0 and "lane-event at root: Z" in err, f"{name}: lane-event runs at the root, got {rc}: {err}")
                rc, err = run_hook(cmd, cwd, NOT_COMMIT, env)
                check(rc == 0 and err == "", f"{name}: no NET_LANE, the lane-event hook does nothing, got {rc}: {err}")
        c.append("coord/architect/REVIEWS.md", "\n### R-008 — dup\n")
        for name, cwd, env in variants:
            rc, err = run_hook(lint[0], cwd, BAD_COMMIT, env)
            check(rc == 2 and "BLOCK" in err, f"{name}: a commit over a reused ID still blocks, got {rc}: {err}")
        # A missing script fails open: WARN + exit 0, never exit 2 (which would refuse every Bash call).
        os.remove(c.path("tools/githooks/claude-coord-lint.sh"))
        os.remove(c.path("tools/hook_commit_guard.luau"))
        os.remove(c.path("tools/githooks/lane-event.sh"))
        for name, cwd, env in variants:
            for cmd in cmds:
                rc, err = run_hook(cmd, cwd, BAD_COMMIT, dict(env, **LANE_ENV))
                check(rc == 0 and "WARN" in err, f"{name}: a missing hook script passes with a WARN, got {rc}: {err}")
        # Outside any repo with no CLAUDE_PROJECT_DIR there is nothing to anchor to: also WARN + exit 0.
        for cmd in cmds:
            rc, err = run_hook(cmd, outside, NOT_COMMIT, dict(base, **LANE_ENV))
            check(rc == 0 and "WARN" in err, f"no project dir at all passes with a WARN, got {rc}: {err}")
    finally:
        c.close()
        shutil.rmtree(bin_dir, ignore_errors=True)
        shutil.rmtree(outside, ignore_errors=True)


# (name, old, new): applied to every hook command that contains `old`; at least one must.
HOOK_MUTANTS = [
    ("cwd-relative again (pre-R-196)", 'd="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null)}"; ', 'd=.; '),
    ("no git fallback", "${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null)}", "$CLAUDE_PROJECT_DIR"),
    ("env var ignored", "${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null)}", "$(git rev-parse --show-toplevel 2>/dev/null)"),
    ("no cd to the root", 'cd "$d" && ', ""),
    ("missing script blocks", "; fi", "; exit 2; fi"),
    # R-234: the lane-event hook's own mutants
    ("lane-event ungated", '[ -n "${NET_LANE:-}" ] || exit 0; ', ""),
    ("lane-event without the cd", 'cd "$d" && . tools/githooks/lane-event.sh', ". tools/githooks/lane-event.sh"),
    ("lane-event missing script fails", 'so the lane event is skipped" >&2; fi', 'so the lane event is skipped" >&2; exit 1; fi'),
]


class HookCommands(unittest.TestCase):
    def test_settings_hooks_anchored(self):
        row_hooks_anchored(hook_commands())

    def test_every_hook_mutant_is_killed(self):
        cmds = hook_commands()
        survivors = []
        for name, old, new in HOOK_MUTANTS:
            self.assertTrue(any(old in c for c in cmds), f"hook mutant {name!r}: anchor not found")
            try:
                # static=False: each mutant must be caught by what the commands do, not by their text
                row_hooks_anchored([c.replace(old, new) for c in cmds], static=False)
                survivors.append(name)
            except AssertionError:
                pass
        self.assertEqual(survivors, [], f"hook mutants not killed: {survivors}")

    def test_pre_r196_commands_fail(self):
        old = ["lune run tools/hook_commit_guard", "sh tools/githooks/claude-coord-lint.sh"]
        with self.assertRaises(AssertionError):
            row_hooks_anchored(old, static=False)

    def test_pre_r234_lane_event_fails(self):
        # R-234: the c567a26 lane-event command, cwd-relative without CLAUDE_PROJECT_DIR, fails the row
        cmds = [c for c in hook_commands() if "lane-event.sh" not in c] + [PRE_R234_LANE]
        with self.assertRaises(AssertionError):
            row_hooks_anchored(cmds, static=False)


if __name__ == "__main__":
    unittest.main()
