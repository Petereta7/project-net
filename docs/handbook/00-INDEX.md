# Project NET handbook (start here)

Our working procedures as short, separate notes. Read only the note you need for the step you're on.
That keeps Claude Code context small.

- **Binding order:** `coord/PROTOCOL.md` (the loop) → this handbook (how to do each step well) → `docs/research/library/` (the
  research behind it, with sources).
- **If two of these disagree, PROTOCOL wins.** Report the conflict in QUESTIONS (coders) or fix the note (Architect).
- **Owner:** the Architect (`docs/**`). Coders read, never edit. Adopted Dec 3 2026 (human: "do them all").
- **Obsidian:** open the repo's `docs/` folder as a vault. The notes use plain relative links, so they work in Obsidian and on GitHub.

## Notes

| # | Note | Read when |
|---|---|---|
| 01 | [Roles, lanes and ownership](01-roles-and-ownership.md) | First run of any agent; any "may I edit X?" doubt |
| 02 | [Task lifecycle and template](02-task-lifecycle.md) | Writing a task (Architect) / picking and claiming one (Coder) |
| 03 | [Order of operations](03-order-of-operations.md) | Before starting any feature or fix |
| 04 | [Coder checklists: before you start, before you push](04-coder-checklists.md) | **Every iteration** (coders) |
| 05 | [Validation ladder and the sim](05-validation-ladder.md) | Choosing which checks a change needs; any hash / phase-standard work |
| 06 | [Debugging procedure](06-debugging.md) | Something is wrong and the cause isn't obvious in 10 minutes |
| 07 | [Feature flags lifecycle](07-feature-flags.md) | Adding, measuring, flipping or deleting a `Config` switch |
| 08 | [Studio sessions](08-studio-sessions.md) | Lane A, before any Studio / MCP work |
| 09 | [Architect review and check-ins](09-architect-review.md) | Architect: every review and every check-in |
| 10 | [Human touchpoints](10-human-touchpoints.md) | Anything only the human can do or decide |
| 11 | [Architecture rules for the codebase](11-architecture-rules.md) | Designing a module, a refactor, anything touching shared / sim code |
| 12 | [Lessons](12-lessons.md) | **Every run** (all agents): the repeated mistakes and their fixes, at most 20 lines |

## Other references

- Game design: `docs/GDD.md`
- Code structure: `docs/ARCHITECTURE.md`
- Ball physics: `docs/research/BALL_PHYSICS.md`, `docs/research/PHYSICS_SYSTEM_BREAKDOWN.md`
- Research library index: `docs/research/library/README.md`
