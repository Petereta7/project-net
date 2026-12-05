#!/usr/bin/env python3
"""Lint a prompt for the master-prompt skill's anti-patterns.

Usage:  python3 lint_prompt.py PROMPT_FILE [--original ORIGINAL_FILE] [--repo REPO_ROOT] [--kind task|build|doc]
        echo "prompt text" | python3 lint_prompt.py -

Prints one line per finding: BLOCK (fix before using) or WARN (look at it), then a summary.
Exit code: 1 if any BLOCK finding, else 0.

--original: the user's original request. Checks that its distinctive words survive in the rewrite (no paraphrasing
            away the user's facts) and flags numbers / file-like names that appear in the rewrite but not in the original
            and are not marked as an assumption or as observed (a hint of invented specifics).
--repo:     a repo root; file names that exist there count as observed, not invented.
--kind:     task = 60-250 words of instructions (default); build = up to 400; doc = research / writing / plan (a Format /
            Output slot counts as the definition of done).
If the file holds the skill's prompt-only output (one fenced block, then Assumptions / Questions), only the fenced
prompt is linted. Assumptions / Questions lines never count toward the budget.
"""
import os
import re
import sys

BLOCK_PATTERNS = [
    (r"\bthink (step[- ]by[- ]step|hard(er)?|carefully)\b", "reasoning incantation: effort controls depth, not these words"),
    (r"\btake a deep breath\b", "reasoning incantation"),
    (r"\byou are (a|an) (world[- ]class|expert|senior|seasoned|top|leading|brilliant)\b", "persona boilerplate: no accuracy gain"),
    (r"\b(tip|pay) (you )?\$?\d+", "incentive: no effect on current models"),
    (r"\b(my (job|career|life) depends|very important to my career|you will be (penalized|fired))\b", "stakes/threat: no effect"),
    (r"<\s*(thinking|scratchpad|reasoning)\s*>", "asks for visible reasoning: current models may refuse (reasoning_extraction)"),
    (r"\bdon'?t (be lazy|stop until)\b|\bnever stop\b|\bkeep going no matter\b", "persistence booster: causes over-work; give a done-check"),
    (r"\b(double[- ]check|triple[- ]check) (everything|your work|all)\b", "generic verification: name one specific check instead"),
]
WARN_PATTERNS = [
    (r"\b(CRITICAL|IMPORTANT|MUST|NEVER|ALWAYS)\b", "emphasis word in caps: current Claude over-applies it; use plain wording + the reason"),
    (r"\bbe thorough\b|\bbe comprehensive\b", "thoroughness booster: usually ordinary text; prefer concrete criteria"),
    (r"\b(avoid|don'?t make it look) (a )?generic\b|\bAI look\b", "vague design negative: name specific exclusions"),
    (r"\buse (a )?sub-?agents? to verify\b", "standing delegation line: causes over-delegation"),
]
CAPS_WORD = re.compile(r"\b[A-Z]{4,}\b")
ALLOWED_CAPS = {"JSON", "HTML", "HTTP", "HTTPS", "YAML", "TODO", "README", "CLAUDE", "SKILL", "LUFS", "UTF8", "CSV", "XML", "NOTE", "WARN", "BLOCK", "PASS", "FAIL", "DONE", "GOAL", "SCOPE", "RETURN", "BACKGROUND", "START", "HERE", "TOOLS", "EFFORT", "WHEN", "SOURCES", "WHY"}


def words(text: str) -> list[str]:
    return re.findall(r"[A-Za-z0-9_'./-]+", text)


def unwrap(text: str) -> str:
    # The skill's prompt-only output: one fenced block holding the prompt. Lint the prompt itself.
    blocks = re.findall(r"```[^\n]*\n(.*?)```", text, flags=re.S)
    if len(blocks) == 1 and len(blocks[0]) > len(text) * 0.4:
        return blocks[0]
    return text


def instruction_text(text: str) -> str:
    # Word budget: drop long pasted lines (logs, data) and the Assumptions / Questions lines.
    keep = []
    for l in text.splitlines():
        if len(l) >= 400 or re.match(r"\s*(assumptions?|questions?)\b", l, flags=re.I):
            continue
        keep.append(l)
    return "\n".join(keep)


def repo_names(root: str) -> set[str]:
    names: set[str] = set()
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if not d.startswith(".") and d not in ("node_modules", "out", "logs")]
        names.update(f.lower() for f in filenames)
    return names


def main() -> int:
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        return 2
    original = None
    kind = "task"
    repo = None
    if "--repo" in args:
        i = args.index("--repo")
        repo = repo_names(args[i + 1])
        del args[i : i + 2]
    if "--original" in args:
        i = args.index("--original")
        original = open(args[i + 1], encoding="utf-8").read()
        del args[i : i + 2]
    if "--kind" in args:
        i = args.index("--kind")
        kind = args[i + 1]
        del args[i : i + 2]
    src = args[0]
    text = unwrap(sys.stdin.read() if src == "-" else open(src, encoding="utf-8").read())

    findings: list[tuple[str, str]] = []
    for pat, why in BLOCK_PATTERNS:
        for m in re.finditer(pat, text, flags=re.I):
            findings.append(("BLOCK", f'"{m.group(0)}": {why}'))
    for pat, why in WARN_PATTERNS:
        flags = 0 if pat.startswith(r"\b(CRITICAL") else re.I
        for m in re.finditer(pat, text, flags=flags):
            findings.append(("WARN", f'"{m.group(0)}": {why}'))
    shouty = [w for w in CAPS_WORD.findall(text) if w not in ALLOWED_CAPS and w not in {"CRITICAL", "IMPORTANT", "MUST", "NEVER", "ALWAYS"}]
    if len(shouty) >= 3:
        findings.append(("WARN", f"{len(shouty)} all-caps words ({', '.join(sorted(set(shouty))[:6])}): shouting reads as emphasis"))

    n = len(words(instruction_text(text)))
    lo, hi = (60, 400) if kind == "build" else (60, 250)
    if n < lo:
        findings.append(("WARN", f"{n} words of instructions: probably still missing goal / scope / done (budget {lo}-{hi})"))
    elif n > hi * 1.25:
        findings.append(("WARN", f"{n} words of instructions: over budget ({lo}-{hi}); move bulk into a file the prompt points to"))

    low = text.lower()
    done_re = r"\b(done when|done:|acceptance|definition of done|success (criteria|means)|finished when|check:|verify by|evidence)\b"
    if kind == "doc":
        done_re = done_re[:-3] + r"|format:|output:|deliver)\b"
    if not re.search(done_re, low):
        findings.append(("WARN", "no definition of done / check / evidence found"))
    if not re.search(r"\b(goal|purpose|so that|because|why|in order to|for (the|my|our) )", low):
        findings.append(("WARN", "no goal / reason found: say why, or write 'Why: open' (never invent one)"))

    if original is not None:
        ow = {w.lower() for w in words(original) if len(w) > 3}
        rw = {w.lower() for w in words(text)}
        lost = sorted(ow - rw)
        if lost and len(lost) > max(2, len(ow) // 4):
            findings.append(("WARN", f"user words missing from the rewrite: {', '.join(lost[:10])} (keep the user's facts verbatim)"))
        marked = re.compile(r"\[(assumption|ask|observed)[^\]]*\]|assum|observed|open:", re.I)
        for line in text.splitlines():
            if marked.search(line):
                continue
            for tok in re.findall(r"\b[\w.-]+\.(?:luau|lua|py|ts|tsx|js|md|json|png|jpg|rbxl|csv)\b", line):
                if tok.lower() in original.lower() or (repo is not None and tok.lower() in repo):
                    continue
                findings.append(("WARN", f'"{tok}" is in neither the request nor the repo, and not labelled: invented?'))

    for level, msg in findings:
        print(f"{level}  {msg}")
    blocks = sum(1 for l, _ in findings if l == "BLOCK")
    print(f"--- {n} instruction words; {blocks} BLOCK, {len(findings) - blocks} WARN")
    return 1 if blocks else 0


if __name__ == "__main__":
    sys.exit(main())
