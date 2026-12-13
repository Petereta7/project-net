# 12 · Lessons (read every run; at most 20 lessons)

These are the mistakes we have made more than once and the rule that now prevents each one.
- **Owner:** the Architect. Each lesson names its fix.
- **Rule L0:** a mistake that happens **twice** gets an automatic check (lint, test row, hook or CI step), not just another line here.
- **Retiring a lesson:** when its check lands, the lesson moves to "Retired" with the check's name.

| # | Who | Mistake (seen in) | Rule now | Automatic check |
|---|---|---|---|---|
| L1 | Architect | The same R/T ID was issued twice (R-031, R-077, R-112, T-158, R-190) | Re-read STATE right after the pull, before writing any ID | T-176 `coord_lint` ✓ (pre-commit via `core.hooksPath`, CI coord-lint.yml) |
| L2 | Architect | An edit script wrote TASKS into STATE (3a08d2e) | Re-read each file inside the script before editing it; assert STATE starts with `# Architect state` | T-176 header check ✓ |
| L3 | Coder | A FLAG tag on the value line turned CI red (R-188, 92cb57d) | The `-- FLAG …` tag goes on its own line above the key | FlagLedger spec ✓ |
| L4 | Coder | A clamp hid a wrong value instead of fixing it | Find the value's source; a clamp is never the fix ([06](06-debugging.md)) | none (review) |
| L5 | Coder | Motion depended on frame rate (R-190: the dive lunge was 23.0 / 22.0 / 21.4 studs at 30 / 60 / 144 fps) | Drive motion by time, not frames; add 30 / 60 / 144 fps rows | fps rows in the spec ✓ |
| L6 | Coder | An exit path was missed (R-193: reset mid-dive kept the lunge running) | For every new state, write the rows for reset, death, rally end and task change (class D) | rows in the spec ✓ |
| L7 | Coder A | A Studio fit was claimed as matched when it wasn't (R-191 pass 1), and an unlabelled capture couldn't be read (A-172) | Captures come as labelled pairs: same contact or frame, before vs after, with the clip beside them | none (review) |
| L8 | Both | An experiment's margins were stated after the result (A-180) | Declare the rule and its margins before running, in the form "CI upper bound ≤ 0" ([05](05-validation-ladder.md)) | none (review) |
| L9 | Coder | Duplicate work: two lanes did the same retag (A-171) | Pull and read CLAIMS right before claiming; a push that loses the race drops its copy | claim push ✓ |
| L10 | Human / Coder | A git clone inside OneDrive broke checkouts (B Nov 30, A Dec 4) | Keep every clone outside OneDrive (`C:\NET`) | none |
| L11 | Architect | Work was accepted before CI finished (CI runs can lag up to 45 min) | Accept only on green CI for that commit or a later one that contains it | none (review) |
| L13 | Coder A / Architect | Pose fits matched angle tables from a different camera than the reference, and the run came out stiff (R-191 passes 1–2) | Judge poses on **filled silhouettes** from three cameras (the reference's, the side, the gameplay camera), and follow the pose rules ([MOTION_POSE_DESIGN §5](../research/library/MOTION_POSE_DESIGN.md)) | none (review) |
| L12 | Architect | Timing data was misread: coder commits are stamped PST, Architect commits UTC | Convert before measuring gaps or ages | none |
| L14 | Coder lanes | Two lanes used the same `/tmp/rc.bak` (Git Bash `/tmp` is shared); C's restore read A's backup (T-207, caught by check_all) | Scratch files live in the lane's own worktree (`.cache/<task>-*`), never a shared `/tmp` | check_all ✓ |
| L15 | Architect | Half the week's reviews (51 of 120, R-090 … R-209) named no bug class, so the weekly look-back could not count them (Dec 6); again 18 of 51 (R-210 … R-260, Dec 13) while the check was still OPEN | Every R header says `class <A–L>` or a quoted named class (e.g. `class "sim ≠ game"`) | T-217 coord_lint rule (queued) |
| L16 | Architect / Coder C | A check that only CI ran turned main red, twice in one week: `selftest` (R-234, check_all didn't run `test_coord_lint.py`) and `skill_sync` (R-236, the Architect's commit; its hook runs only coord_lint) | Before pushing, run every check CI runs on the paths you changed; when CI has a check your local run lacks, add it to the local run in the same commit | R-234: check_all runs `test_coord_lint.py` ✓; R-236: T-276 (pre-commit mirror compare) |

## Retired
(none yet)
