# Coder status reports

> Owner: **Coder** (Claude Code). Append newest at the bottom. Format:
>
> ```
> ### T-### — DONE @ abc1234   (or: BLOCKED on Q-###, or: R-### FIXED @ abc1234)
> - Checks: stylua ✓ | selene ✓ | tests N/N ✓ | rojo build ✓ | CI ✓/✗ | Studio playtest ✓/skipped (why)
> - What changed: ...
> - Notes for Architect: ...
> ```


### T-001 — DONE @ 0453ad1
- Checks: stylua ✓ | selene ✓ | tests ✓ (stub runner) | rojo build ✓ | luau-lsp analyze ✓ (skips: no src files yet) | CI ✓ | Studio playtest n/a (no Playtest section)
- Tool versions (all pinned versions exist, no changes to rokit.toml): Rojo 7.7.1, selene 0.32.0, StyLua 2.6.0, Lune 0.11.1, luau-lsp 1.70.1 (Rokit 1.2.0 locally).
- CI run: https://github.com/Petereta7/project-net/actions/runs/45107417006 — `completed success` (run 45107417006).
- What changed:
  - `.github/workflows/ci.yml`: Rokit installed via `CompeyDev/setup-rokit@v0.2.1` (with GITHUB_TOKEN, avoids API rate limits) instead of the curl script; prints tool versions; new "Type check (luau-lsp)" step.
  - `tools/analyze.sh`: downloads Roblox definitions pinned to the installed luau-lsp tag (`scripts/globalTypes.None.d.luau` @ 1.70.1) into `.cache/` (gitignored), runs `rojo sourcemap`, then `luau-lsp analyze --platform=roblox --sourcemap --definitions=@roblox=...` on `src`. Verified locally that definitions load and a deliberate type error fails the step. It skips cleanly while `src/` has no `.luau` files (luau-lsp errors on "no files").
  - `tests/run.luau`: placeholder so `lune run tests/run` passes; T-003 replaces it.
  - `.gitattributes`: `* text=auto eol=lf`. The human's Git has `core.autocrlf=true`, which would check files out as CRLF and break `stylua --check` (stylua.toml requires Unix endings).
- Notes for Architect:
  - `rojo serve` syncing into Studio is a human step (Rojo plugin); not verifiable from here until Studio MCP is connected.
  - Coder commits use repo-local git identity `Claude (Coder) <noreply@anthropic.com>`, mirroring the Architect's.
