# Claude skills for Project NET

Each folder is a Claude skill (a `SKILL.md` plus `scripts/` and `references/`). Both were built and tested Dec 4 2026 at the human's request.

| Skill | Use it for |
|---|---|
| [`vfx-flipbook/`](vfx-flipbook/SKILL.md) | Making or reviewing Roblox VFX: flipbook sheets (smear, burst, ring, sparks, speed lines), trail and beam specs, ParticleEmitter settings, readability, flash safety and mobile cost. `make_sheet.py` generates, `check_sheet.py` validates (PASS/FAIL), `emitter_spec.py` prints the Luau config. |
| [`game-sfx/`](game-sfx/SKILL.md) | Designing, generating, processing, checking and wiring sound effects: per-action volleyball recipes, loudness (−18 LUFS one-shots, ≤ −2 dBTP), Roblox audio rules, licensing, A/B listening reels. `synth_sfx.py` makes placeholders, `process_sfx.py` normalises and converts, `check_sfx.py` validates. |
| [`master-prompt/`](master-prompt/SKILL.md) | Turning a short request into a complete brief (goal and why, the user's facts verbatim, scope, a pass/fail definition of done, format), then running it or handing back the prompt; also delegation briefs for subagents and coder lanes. `scripts/lint_prompt.py` flags anti-patterns and invented specifics. Research behind it: `docs/research/library/PROMPTING.md`. Built Dec 5 2026. |

To load them in the coders' Claude Code sessions, see T-191 (copy into `.claude/skills/`). The human can also save the `.skill` files to his account.
