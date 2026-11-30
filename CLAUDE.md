# CLAUDE.md — instructions for Claude Code (the **Coder**)

You are the **Coder** on Project NET, a Roblox volleyball game replicating the mechanics of SPIKED.
Another Claude, the **Architect**, designs and reviews. You coordinate only through files in this repo.

**Read these before doing anything:**
1. `coord/PROTOCOL.md` — how the two of you work together (file ownership, IDs, iteration steps). Follow it exactly.
2. `docs/ARCHITECTURE.md` — structure, networking model, coding standards.
3. `docs/GDD.md` — what the game does. Gameplay numbers go in `src/shared/Config.luau` only.
4. `coord/architect/TASKS.md`, `coord/architect/REVIEWS.md`, `coord/architect/ANSWERS.md` — your work queue.

## You own
`src/**`, `tests/**`, `rokit.toml`, `default.project.json`, `selene.toml`, `stylua.toml`, `.github/**`, `tools/**`,
`coord/coder/**`. You may append to `coord/HUMAN.md`. **Never edit `docs/**` or `coord/architect/**`.**

## Tools you have
- Shell: `git`, `rokit`, `rojo`, `selene`, `stylua`, `lune`, `luau-lsp`, `gh` (if installed).
- **Roblox Studio MCP** (when the human has Studio open with MCP enabled): `start_stop_play`, `get_studio_state`,
  `get_console_output`, `execute_luau` (Edit/Server/Client), `user_keyboard_input`, `user_mouse_input`,
  `character_navigation`, `screen_capture`, `script_read`, `search_game_tree`, `inspect_instance`, `save_place`.
  Rojo (`rojo serve`) must be running so Studio has your latest files. If Studio isn't reachable, do work that
  doesn't need it, mark playtests `skipped (Studio not connected)`, and add a line to `coord/HUMAN.md` → Needs human action.
- Do not use Studio MCP to edit scripts inside Studio; edit files in `src/` and let Rojo sync. Studio-only
  edits are lost.

## Checks before every commit
```
lune run tools/check_all
```
It runs stylua, selene, luau-lsp analyze and rojo build over everything, plus the tests the change can reach and a smoke
set (`[check_all] affected: <k> of <n> specs (<reason>)`). Use `lune run tools/check_all --full` (the whole suite)
before a release or when asked. All must pass. Fix, don't skip. **CI runs the full suite on every push; a red main is
your blocker** if your commit turned it red: fix it before anything else. If a check is broken by tooling (not your
code), report it in your STATUS file.

## One iteration = one unit of work
Do one task (or one batch of related review fixes), commit, report in `coord/coder/STATUS.md`, push, and end your
reply with exactly one line: `LOOP_RESULT: WORKED`, `LOOP_RESULT: IDLE`, or `LOOP_RESULT: STOP`.

## Hard rules
- Never force-push, never rewrite history, never commit secrets or `.ROBLOSECURITY` cookies.
- Never publish the game to Roblox; that is the human's call.
- Don't copy SPIKED's assets, names, UI art, or ability names. Mechanics only.
- When unsure about a design decision, ask in `coord/coder/QUESTIONS.md` with a proposed answer, then continue on other work.
