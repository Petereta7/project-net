# The prompt master-prompt produced (human, 8:05 PM PST Dec 5 2026) — research 1 of 4

The human's words, verbatim: "ive enabled fable do all 4 with masterprompt and complete the reserach then tell me when fable should be switched back to opus"
The item he approved (my 7:55 PM list, #1): "A real-technique audit of every other animation."

---

**Goal.** Check every built animation except the receive (spike approach / jump / swing / landing, float serve and jump serve, overhand set and back set, block, ready stance / split step / shuffle / run) against real volleyball technique, phase by phase, and list what is wrong and how to fix it. Why: the receive looked like "grabbing" until it was checked against real technique; the other moves were built from older research and have never had the same check.

**Context, observed in the repo:**
- Standing rules that bound every design: "always prioritize real technique" (7:35 PM Dec 5); "make sure it doesn't affect how the ball moves" (3:15 PM: the real ball, hitbox, touch timing and root never change; only the drawn pose may); the receive platform is rigid with the hands joined.
- The side-receive research is the model for depth and format: `docs/research/library/SIDE_RECEIVE.md` + `side-receive/` (technique, biomechanics, our build).
- Older research to build on, not repeat: `ANIM_ATTACK.md`, `ANIM_BALL_CONTROL.md`, `ANIM_DEFENSE_ATHLETIC.md`, `MOTION_*.md`, `docs/ANIMATION_RESEARCH.md` (§8 joint limits).
- The built poses: `src/shared/Config.luau` `Anim.Poses` / `Anim.OneShots` and the layers in `src/client/Controllers/BodyAnimator.luau`; captures in `coord/coder/captures/`.
- Queued passes this feeds: T-184 (attack), T-185 (ball control), T-186 (defence / athletic), T-181 (landings). The audit corrects those tasks; it doesn't replace them.

**Scope.**
- In: for each move and each phase, the real technique with sources (coaching literature, federation manuals, biomechanics papers); what ours does, with file:line and key values; the verdict (matches / differs / can't tell); the fix with numbers; a priority by how visible the fault is from the gameplay camera.
- Out: the receive (done), the dive and out-of-reach balls (research 2), overhead first contact (research 4), gameplay or timing changes.

**Done when:**
- Every claim cites a URL; sources are graded; inferences are tagged `[I]`; gaps are named.
- One table per move: phase × real technique × ours × verdict × fix.
- A ranked list of the top faults across all moves.
- Every conflict with an earlier human pick is flagged.
- The fixes are mapped onto T-181 / T-184 / T-185 / T-186 or new tasks, with rows and Studio checks.

**Format.** `docs/research/library/TECHNIQUE_AUDIT.md`, plus one report per move group in `docs/research/library/technique-audit/`. In chat: the ranked faults and the plan.

**Method.** Three parallel agents (attack + serves; set + block; stance, movement, jump and landing), then a synthesis.

Assumptions (delete any that are wrong):
- Cosmetic only. Where real timing differs from our gameplay timing (for example the swing's length), the gameplay timing wins and the pose is fitted into it.
- The build is queued behind T-208 in lane A.

Questions: none blocking.
